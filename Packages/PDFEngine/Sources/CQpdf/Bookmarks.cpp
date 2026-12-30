#include "Bookmarks.hpp"

namespace omni {

namespace {

/// No book needs more levels. A damaged file could have any number.
constexpr int deepest = 50;

std::vector<Bookmark> read(const Object &parent, Targets &targets, std::set<QPDFObjGen> &seen, int depth) {
    std::vector<Bookmark> result;
    if (depth > deepest) return result;
    auto line = lookup(parent, "/First");
    while (line.isDictionary() && line.isIndirect() && seen.insert(line.getObjGen()).second) {
        targets.settle(line);
        result.push_back({line, read(line, targets, seen, depth + 1)});
        line = line.getKey("/Next");
    }
    return result;
}

/// Connects the lines with each other. Returns how many of them can be seen below an open parent.
int link(Object parent, const std::vector<Bookmark> &lines) {
    const auto null = Object::newNull();
    int visible = 0;
    for (size_t index = 0; index < lines.size(); ++index) {
        auto line = lines[index].line;
        line.replaceKey("/Parent", parent);
        line.replaceKey("/Prev", index > 0 ? lines[index - 1].line : null);
        line.replaceKey("/Next", index + 1 < lines.size() ? lines[index + 1].line : null);
        long long count = 0;
        const bool isOpen = line.getKey("/Count").getValueAsInt(count) && count > 0;
        const int inside = link(line, lines[index].kids);
        line.replaceKey("/Count", inside == 0 ? null : Object::newInteger(isOpen ? inside : -inside));
        visible += 1 + (isOpen ? inside : 0);
    }
    parent.replaceKey("/First", lines.empty() ? null : lines.front().line);
    parent.replaceKey("/Last", lines.empty() ? null : lines.back().line);
    return visible;
}

} // namespace

Targets::Targets(QPDF &pdf) : names(pdf), pages(pdf.getAllPages()) {}

Object Targets::target(const Object &source) {
    const auto action = lookup(source, "/A");
    auto target = lookup(source, "/Dest");
    if (target.isNull() && lookup(action, "/S").isNameAndEquals("/GoTo")) target = lookup(action, "/D");
    if (target.isName() || target.isString()) target = names.resolveNamedDest(target);
    return target;
}

void Targets::settle(Object source) {
    const auto given = lookup(source, "/Dest");
    auto parts = items(target(source));
    if (parts.empty()) {
        // In another file, the same name could mean another page.
        if (given.isName() || given.isString()) source.removeKey("/Dest");
        return;
    }
    // Some apps write the number of the page. It would be wrong as soon as pages move.
    long long number = 0;
    if (parts[0].getValueAsInt(number) && number >= 0 && static_cast<size_t>(number) < pages.size()) {
        parts[0] = pages[static_cast<size_t>(number)];
    }
    source.replaceKey("/Dest", Object::newArray(parts));
    source.removeKey("/A");
}

std::vector<Bookmark> readBookmarks(QPDF &pdf, Targets &targets) {
    std::set<QPDFObjGen> seen;
    return read(pdf.getRoot().getKey("/Outlines"), targets, seen, 0);
}

void pruneBookmarks(std::vector<Bookmark> &lines) {
    std::vector<Bookmark> left;
    for (auto &bookmark : lines) {
        const bool hadKids = !bookmark.kids.empty();
        pruneBookmarks(bookmark.kids);
        const auto target = items(bookmark.line.getKey("/Dest"));
        // The page behind it is null when it is gone.
        const bool leadsNowhere = !target.empty() && target[0].isNull();
        if (leadsNowhere) bookmark.line.removeKey("/Dest");
        // A structure element can be a second way to the same page.
        bookmark.line.removeKey("/SE");
        const bool isHeading = target.empty() && hadKids;
        if (!bookmark.kids.empty() || !(leadsNowhere || isHeading)) left.push_back(std::move(bookmark));
    }
    lines = std::move(left);
}

std::vector<Bookmark> adoptBookmarks(QPDF &pdf, const std::vector<Bookmark> &lines) {
    std::vector<Bookmark> result;
    for (const auto &bookmark : lines) {
        auto line = bookmark.line;
        // These would bring all the other lines with them.
        for (const auto *key : {"/First", "/Last", "/Next", "/Prev", "/Parent", "/SE"}) line.removeKey(key);
        result.push_back({pdf.copyForeignObject(line), adoptBookmarks(pdf, bookmark.kids)});
    }
    return result;
}

Bookmark makeBookmark(QPDF &pdf, const Object &title, const Object &page, std::vector<Bookmark> kids) {
    auto line = Object::newDictionary();
    line.replaceKey("/Title", title);
    line.replaceKey("/Dest", Object::newArray({page, Object::newName("/Fit")}));
    return {pdf.makeIndirectObject(line), std::move(kids)};
}

void writeBookmarks(QPDF &pdf, const std::vector<Bookmark> &lines) {
    auto root = pdf.getRoot();
    if (lines.empty()) {
        root.removeKey("/Outlines");
        return;
    }
    auto table = root.getKey("/Outlines");
    if (!table.isDictionary()) {
        table = pdf.makeIndirectObject(Object::newDictionary());
        table.replaceKey("/Type", Object::newName("/Outlines"));
        root.replaceKey("/Outlines", table);
    }
    table.replaceKey("/Count", Object::newInteger(link(table, lines)));
}

} // namespace omni
