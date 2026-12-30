// What an added file has besides its pages.

#ifndef MERGING_HPP
#define MERGING_HPP

#include "Bookmarks.hpp"
#include "Changing.hpp"

namespace omni {

/// Takes the fields out of a form that have their place on other pages than these.
void pruneOthers(QPDF &pdf, const std::set<size_t> &pages);

/// Before the pages are copied: leaves only what belongs to them. Returns the table of contents.
std::vector<Bookmark> prepareFile(Change &change, QPDF &pdf, const std::set<size_t> &pages);

/// After the pages were copied: takes over the form and the layers.
void adoptFile(Change &change, QPDF &file);

} // namespace omni

#endif
