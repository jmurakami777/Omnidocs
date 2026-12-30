// One change of a file, from the recipe to the report. The steps are in several files.

#ifndef CHANGING_HPP
#define CHANGING_HPP

#include "Support.hpp"

#include <map>
#include <set>

namespace omni {

/// The recipe does not fit to the file. That is a mistake of the app.
struct WrongRecipe {};

struct Change {
    std::unique_ptr<QPDF> pdf;
    /// `PDFRecipe.swift` knows its entries. All numbers count from 0.
    Object recipe = Object::newNull();
    /// Every page is a picture that the app has drawn.
    std::unique_ptr<QPDF> pictures;
    std::vector<QPDFPageObjectHelper> picturePages;
    /// Files of which pages are added. Everything that was read has to live until the new file is written.
    std::vector<std::unique_ptr<QPDF>> files;
    /// What the new file does not have any more, so that the app can say it.
    std::set<std::string> losses;

    /// A picture in the form in which pages and marks show it.
    Object look(const Object &number);

private:
    std::map<size_t, Object> looks;
};

/// A number of the recipe that belongs to a list.
size_t position(const Object &number, size_t count);

/// An object of the file, for which the recipe has two numbers.
Object object(Change &change, const Object &numbers);

/// Takes fields or their places out of the form. Parents that have no children any more go, too.
void prune(QPDF &pdf, std::set<QPDFObjGen> gone);

/// A signature that does not fit any more looks like a forgery. Only its picture stays on the page.
void retireSignatures(Change &change, QPDF &pdf);

/// Writes values and pictures into the fields of the form.
void setFields(Change &change);

/// Brings the pages into the order of the recipe, with everything that depends on it: bookmarks, the names of
/// pages, and the forms and layers of added files. Returns them.
std::vector<QPDFPageObjectHelper> arrangePages(Change &change);

/// Takes everything out of the lists of these pages that they do not show.
/// - Parameter isStrict: for a redaction. Then a damaged page keeps only what can be read of it.
void removeUnused(QPDF &pdf, const std::vector<QPDFPageObjectHelper> &pages, bool isStrict);

/// The table that describes the pages for screen readers. It repeats their texts.
void removeTags(Change &change);

/// Marks, direction, crop, invisible text, and for a redaction a picture in the place of everything.
void changePage(Change &change, QPDFPageObjectHelper page, const Object &entry);

/// Makes fields, or everything that lies on the pages, a part of the pages.
void flatten(Change &change);

} // namespace omni

#endif
