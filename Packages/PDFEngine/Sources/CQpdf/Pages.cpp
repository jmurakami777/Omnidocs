#include "Bookmarks.hpp"
#include "Changing.hpp"
#include "Merging.hpp"

#include <qpdf/QPDFPageDocumentHelper.hh>
#include <qpdf/QPDFPageLabelDocumentHelper.hh>

#include <algorithm>

namespace omni {

namespace {

/// A page of the new file.
struct Place {
    /// 0 is the file itself.
    size_t file = 0;
    size_t number = 0;
    bool isBlank = false;
    Object page = Object::newNull();
};

using Places = std::vector<Place>;

Object blankPage(const std::vector<Object> &size) {
    auto page = Object::newDictionary();
    page.replaceKey("/Type", Object::newName("/Page"));
    page.replaceKey("/MediaBox", Object::newArray({Object::newInteger(0), Object::newInteger(0), size[0], size[1]}));
    page.replaceKey("/Resources", Object::newDictionary());
    return page;
}

Places readPlaces(Change &change) {
    std::vector<std::vector<QPDFPageObjectHelper>> pages = {QPDFPageDocumentHelper(*change.pdf).getAllPages()};
    for (const auto &file : change.files) pages.push_back(QPDFPageDocumentHelper(*file).getAllPages());
    std::set<std::pair<size_t, size_t>> used;
    Places places;
    for (const auto &entry : items(change.recipe.getKey("/Pages"))) {
        Place place;
        const auto size = items(lookup(entry, "/Blank"));
        const auto file = lookup(entry, "/File");
        if (size.size() == 2) {
            place.isBlank = true;
            place.page = blankPage(size);
        } else {
            place.file = file.isNull() ? 0 : position(file, pages.size());
            place.number = position(lookup(entry, "/Page"), pages[place.file].size());
            // qpdf would make a copy without saying it.
            if (!used.insert({place.file, place.number}).second) throw WrongRecipe();
            place.page = pages[place.file][place.number].getObjectHandle();
        }
        places.push_back(place);
    }
    if (places.empty()) throw WrongRecipe();
    return places;
}

bool isUnchanged(const Places &places, size_t count) {
    if (places.size() != count) return false;
    for (size_t index = 0; index < count; ++index) {
        if (places[index].file != 0 || places[index].isBlank || places[index].number != index) return false;
    }
    return true;
}

/// The numbers of the pages that are taken from a file.
std::set<size_t> numbers(const Places &places, size_t file) {
    std::set<size_t> result;
    for (const auto &place : places) {
        if (place.file == file && !place.isBlank) result.insert(place.number);
    }
    return result;
}

/// Deleted pages must not stay in the file, only without being shown.
void removeOthers(Change &change, const std::vector<QPDFPageObjectHelper> &old, const Places &places) {
    const auto kept = numbers(places, 0);
    if (kept.size() == old.size()) return;
    for (size_t index = 0; index < old.size(); ++index) {
        if (kept.count(index) != 0) continue;
        change.pdf->replaceObject(old[index].getObjectHandle().getObjGen(), Object::newNull());
    }
    auto root = change.pdf->getRoot();
    // It repeats texts of the pages.
    if (root.getKey("/StructTreeRoot").isDictionary()) change.losses.insert("tags");
    root.removeKey("/StructTreeRoot");
    root.removeKey("/MarkInfo");
    root.removeKey("/Threads");
    // What readers show first can be gone, too.
    const auto opening = root.getKey("/OpenAction");
    const auto target = items(opening.isArray() ? opening : lookup(opening, "/D"));
    if (!target.empty() && target[0].isNull()) root.removeKey("/OpenAction");
}

// MARK: Names of pages

/// What a page is called: a style, a prefix and a number.
struct Label {
    std::string style = "/D", prefix;
    long long number = 1;

    bool follows(const Label &other) const {
        return style == other.style && prefix == other.prefix && number == other.number + 1;
    }

    Object object() const {
        auto entries = Object::newDictionary();
        if (!style.empty()) entries.replaceKey("/S", Object::newName(style));
        if (!prefix.empty()) entries.replaceKey("/P", Object::newString(prefix));
        entries.replaceKey("/St", Object::newInteger(number));
        return entries;
    }
};

/// The names move with their pages. A page without a name gets its number.
void setLabels(Change &change, const Places &places) {
    std::vector<QPDFPageLabelDocumentHelper *> files = {&QPDFPageLabelDocumentHelper::get(*change.pdf)};
    for (const auto &file : change.files) files.push_back(&QPDFPageLabelDocumentHelper::get(*file));
    bool areNamed = false;
    for (auto *file : files) areNamed = areNamed || file->hasPageLabels();
    if (!areNamed) return;
    auto list = Object::newArray();
    Label last;
    for (size_t index = 0; index < places.size(); ++index) {
        const auto &place = places[index];
        Label label;
        label.number = static_cast<long long>(index) + 1;
        const auto old = place.isBlank ? Object::newNull()
                                       : files[place.file]->getLabelForPage(static_cast<long long>(place.number));
        if (old.isDictionary()) {
            const auto style = old.getKey("/S"), prefix = old.getKey("/P");
            label.style = style.isName() ? style.getName() : "";
            label.prefix = prefix.isString() ? prefix.getStringValue() : "";
            old.getKey("/St").getValueAsInt(label.number);
        }
        if (index == 0 || !label.follows(last)) {
            list.appendItem(Object::newInteger(static_cast<long long>(index)));
            list.appendItem(label.object());
        }
        last = label;
    }
    auto tree = Object::newDictionary();
    tree.replaceKey("/Nums", list);
    change.pdf->getRoot().replaceKey("/PageLabels", tree);
}

// MARK: Table of contents

/// Where a line of the table leads, counted in pages of the new file. 0 when nobody knows.
size_t pageNumber(const Bookmark &bookmark, const std::map<QPDFObjGen, size_t> &numbers) {
    const auto target = items(bookmark.line.getKey("/Dest"));
    if (target.empty()) return bookmark.kids.empty() ? 0 : pageNumber(bookmark.kids[0], numbers);
    const auto found = numbers.find(target[0].getObjGen());
    return found == numbers.end() ? 0 : found->second;
}

/// Every added file gets a line with its name, and its own table below that. A file without a table, to which one
/// without a table is added, does not get one, except when the recipe wants it.
void setTable(
    Change &change, std::vector<Bookmark> table, std::vector<std::vector<Bookmark>> added, const Places &places,
    const std::vector<QPDFPageObjectHelper> &pages
) {
    pruneBookmarks(table);
    const auto names = items(change.recipe.getKey("/Files"));
    const auto own = change.recipe.getKey("/Title");
    std::map<QPDFObjGen, size_t> positions;
    std::vector<size_t> starts(names.size() + 1, pages.size());
    for (size_t index = pages.size(); index-- > 0;) {
        positions[pages[index].getObjectHandle().getObjGen()] = index;
        if (!places[index].isBlank) starts[places[index].file] = index;
    }
    bool isWanted = own.isString() || !table.empty();
    for (auto &lines : added) isWanted = isWanted || !lines.empty();
    if (!isWanted) return writeBookmarks(*change.pdf, table);
    if (own.isString() && starts[0] < pages.size()) {
        table = {makeBookmark(*change.pdf, own, pages[starts[0]].getObjectHandle(), std::move(table))};
    }
    for (size_t file = 1; file < starts.size(); ++file) {
        const auto name = lookup(names[file - 1], "/Title");
        if (starts[file] == pages.size() || !name.isString()) continue;
        auto lines = adoptBookmarks(*change.pdf, added[file - 1]);
        pruneBookmarks(lines);
        const auto isBehind = [&](const Bookmark &line) { return pageNumber(line, positions) > starts[file]; };
        table.insert(
            std::find_if(table.begin(), table.end(), isBehind),
            makeBookmark(*change.pdf, name, pages[starts[file]].getObjectHandle(), std::move(lines))
        );
    }
    writeBookmarks(*change.pdf, table);
}

} // namespace

std::vector<QPDFPageObjectHelper> arrangePages(Change &change) {
    QPDFPageDocumentHelper document(*change.pdf);
    const auto old = document.getAllPages();
    const auto places = readPlaces(change);
    if (isUnchanged(places, old.size()) && change.files.empty()) return old;
    // Names have a meaning only in their own file, and only as long as nothing has moved.
    Targets targets(*change.pdf);
    auto table = readBookmarks(*change.pdf, targets);
    pruneOthers(*change.pdf, numbers(places, 0));
    std::vector<std::vector<Bookmark>> added;
    for (size_t index = 0; index < change.files.size(); ++index) {
        added.push_back(prepareFile(change, *change.files[index], numbers(places, index + 1)));
    }
    for (size_t index = old.size(); index > 0; --index) document.removePage(old[index - 1]);
    for (const auto &place : places) document.addPage(QPDFPageObjectHelper(place.page), false);
    removeOthers(change, old, places);
    for (const auto &file : change.files) adoptFile(change, *file);
    const auto pages = document.getAllPages();
    setLabels(change, places);
    setTable(change, std::move(table), std::move(added), places, pages);
    return pages;
}

} // namespace omni
