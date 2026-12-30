#include "Changing.hpp"

#include <sstream>

namespace omni {

namespace {

// MARK: Marks

/// Marks that go, with everything that belongs to them: the window of a note, and the answers to it.
std::set<size_t> leaving(const std::vector<Object> &marks, const std::vector<Object> &numbers) {
    std::set<size_t> result;
    std::set<QPDFObjGen> gone;
    const auto leave = [&](size_t index) {
        result.insert(index);
        if (marks[index].isIndirect()) gone.insert(marks[index].getObjGen());
        const auto window = lookup(marks[index], "/Popup");
        if (window.isIndirect()) gone.insert(window.getObjGen());
    };
    for (const auto &number : numbers) leave(position(number, marks.size()));
    // An answer can have answers, too.
    for (bool goesOn = !result.empty(); goesOn;) {
        goesOn = false;
        for (size_t index = 0; index < marks.size(); ++index) {
            const auto question = lookup(marks[index], "/IRT");
            if (result.count(index) != 0
                || (gone.count(marks[index].getObjGen()) == 0 && gone.count(question.getObjGen()) == 0)) continue;
            leave(index);
            goesOn = true;
        }
    }
    return result;
}

/// What the recipe does not name stays as it is.
void fill(Change &change, Object mark, const Object &entry) {
    const auto entries = entry.getKey("/With");
    if (entries.isDictionary()) {
        for (const auto &key : entries.getKeys()) mark.replaceKey(key, entries.getKey(key));
    }
    for (const auto &key : items(entry.getKey("/Without"))) mark.removeKey(key.getName());
    const auto look = entry.getKey("/Look");
    if (look.isNull()) return;
    auto looks = Object::newDictionary();
    looks.replaceKey("/N", change.look(look));
    mark.replaceKey("/AP", looks);
    mark.removeKey("/AS");
}

void changeMarks(Change &change, Object page, const Object &entry) {
    const auto wanted = items(entry.getKey("/Marks")), unwanted = items(entry.getKey("/Drop"));
    if (wanted.empty() && unwanted.empty()) return;
    const auto old = items(page.getKey("/Annots"));
    auto absent = leaving(old, unwanted);
    std::vector<Object> changed;
    for (const auto &item : wanted) {
        const auto number = item.getKey("/Index");
        if (number.isNull()) {
            changed.push_back(change.pdf->makeIndirectObject(Object::newDictionary()));
        } else {
            const auto index = position(number, old.size());
            if (!old[index].isDictionary()) throw WrongRecipe();
            absent.insert(index);
            changed.push_back(old[index]);
        }
        changed.back().replaceKey("/P", page);
        fill(change, changed.back(), item);
    }
    // What was changed last lies on top, as on the screen.
    std::vector<Object> marks;
    for (size_t index = 0; index < old.size(); ++index) {
        if (absent.count(index) == 0) marks.push_back(old[index]);
    }
    marks.insert(marks.end(), changed.begin(), changed.end());
    page.replaceKey("/Annots", Object::newArray(marks));
}

// MARK: Contents

std::string placed(const std::string &name, const Object::Rectangle &area) {
    std::ostringstream text;
    text.imbue(std::locale::classic());
    text << "q 1 0 0 1 " << area.llx << " " << area.lly << " cm " << name << " Do Q\n";
    return text.str();
}

/// Text that nobody sees, over the picture of a scanned page.
void addLayer(Change &change, QPDFPageObjectHelper page, const Object &number) {
    auto resources = page.getAttribute("/Resources", true);
    if (!resources.isDictionary()) {
        resources = page.getObjectHandle().replaceKeyAndGetNew("/Resources", Object::newDictionary());
    }
    // Other pages can use the same list.
    auto pictures = resources.getKey("/XObject");
    pictures = pictures.isDictionary() ? pictures.shallowCopy() : Object::newDictionary();
    resources.replaceKey("/XObject", pictures);
    int next = 1;
    const auto name = resources.getUniqueResourceName("/Omni", next);
    pictures.replaceKey(name, change.look(number));
    page.addPageContents(change.pdf->newStream("q\n"), true);
    page.addPageContents(change.pdf->newStream("\nQ\n" + placed(name, visibleArea(page))), false);
}

/// Leaves nothing of a page but its picture, so that nobody can bring back what was covered.
void replaceContents(Change &change, QPDFPageObjectHelper page, const Object &number) {
    static const std::set<std::string> kept = {
        "/Type", "/Parent", "/MediaBox", "/CropBox", "/Rotate", "/UserUnit"
    };
    auto entries = page.getObjectHandle();
    std::set<QPDFObjGen> marks;
    for (const auto &mark : items(entries.getKey("/Annots"))) marks.insert(mark.getObjGen());
    prune(*change.pdf, marks);
    const auto area = visibleArea(page);
    for (const auto &key : entries.getKeys()) {
        if (kept.count(key) == 0) entries.removeKey(key);
    }
    auto pictures = Object::newDictionary(), resources = Object::newDictionary();
    pictures.replaceKey("/Omni1", change.look(number));
    resources.replaceKey("/XObject", pictures);
    entries.replaceKey("/Resources", resources);
    entries.replaceKey("/Contents", change.pdf->newStream(placed("/Omni1", area)));
}

} // namespace

void changePage(Change &change, QPDFPageObjectHelper page, const Object &entry) {
    if (!entry.isDictionary()) throw WrongRecipe();
    const auto layer = entry.getKey("/Layer"), picture = entry.getKey("/Picture"), crop = entry.getKey("/Crop");
    if (picture.isNull()) {
        changeMarks(change, page.getObjectHandle(), entry);
    } else {
        replaceContents(change, page, picture);
    }
    if (!layer.isNull()) addLayer(change, page, layer);
    long long degrees = 0;
    if (entry.getKey("/Turn").getValueAsInt(degrees)) {
        if (degrees % 90 != 0) throw WrongRecipe();
        page.rotatePage(static_cast<int>((turn(page) + degrees % 360 + 360) % 360), false);
    }
    if (crop.isRectangle()) page.getObjectHandle().replaceKey("/CropBox", crop);
}

} // namespace omni
