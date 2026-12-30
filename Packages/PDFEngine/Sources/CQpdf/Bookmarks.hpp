// The table of contents of a file.

#ifndef BOOKMARKS_HPP
#define BOOKMARKS_HPP

#include "Support.hpp"

#include <qpdf/QPDFOutlineDocumentHelper.hh>

#include <set>

namespace omni {

struct Bookmark {
    Object line;
    std::vector<Bookmark> kids;
};

/// Finds the pages behind names, which have a meaning only in their own file.
class Targets {
public:
    explicit Targets(QPDF &pdf);

    /// Makes a line of the table or a link lead to its page itself.
    void settle(Object source);

private:
    Object target(const Object &source);

    QPDFOutlineDocumentHelper names;
    std::vector<Object> pages;
};

/// All lines. Their targets are settled.
std::vector<Bookmark> readBookmarks(QPDF &pdf, Targets &targets);

/// Takes out what leads to a page that is gone.
void pruneBookmarks(std::vector<Bookmark> &lines);

/// The lines of another file as objects of this one. The pages they lead to must have been copied before.
std::vector<Bookmark> adoptBookmarks(QPDF &pdf, const std::vector<Bookmark> &lines);

/// A new line that leads to a page.
Bookmark makeBookmark(QPDF &pdf, const Object &title, const Object &page, std::vector<Bookmark> kids);

/// Writes the table anew.
void writeBookmarks(QPDF &pdf, const std::vector<Bookmark> &lines);

} // namespace omni

#endif
