#include "Changing.hpp"

#include <qpdf/QPDFAcroFormDocumentHelper.hh>

namespace omni {

// MARK: Removing

namespace {

/// Whether something is left of a field. No form is nested as deep as 100 levels, but a damaged file could be.
bool isLeft(Object field, std::set<QPDFObjGen> &gone, std::set<QPDFObjGen> &seen, int depth = 0) {
    if (depth > 100 || !field.isDictionary() || gone.count(field.getObjGen()) != 0) return false;
    // A damaged file could lead in a circle.
    if (field.isIndirect() && !seen.insert(field.getObjGen()).second) return false;
    const auto kids = items(field.getKey("/Kids"));
    if (kids.empty()) return true;
    std::vector<Object> rest;
    for (const auto &kid : kids) {
        if (isLeft(kid, gone, seen, depth + 1)) rest.push_back(kid);
    }
    if (rest.size() < kids.size()) field.replaceKey("/Kids", Object::newArray(rest));
    if (rest.empty()) gone.insert(field.getObjGen());
    return !rest.empty();
}

} // namespace

void prune(QPDF &pdf, std::set<QPDFObjGen> gone) {
    auto form = pdf.getRoot().getKey("/AcroForm");
    // An object without a number is not in any list.
    gone.erase(QPDFObjGen());
    if (!form.isDictionary() || gone.empty()) return;
    std::set<QPDFObjGen> seen;
    std::vector<Object> fields, order;
    for (const auto &field : items(form.getKey("/Fields"))) {
        if (isLeft(field, gone, seen)) fields.push_back(field);
    }
    form.replaceKey("/Fields", Object::newArray(fields));
    for (const auto &field : items(form.getKey("/CO"))) {
        if (gone.count(field.getObjGen()) == 0) order.push_back(field);
    }
    if (form.hasKey("/CO")) form.replaceKey("/CO", Object::newArray(order));
    QPDFAcroFormDocumentHelper::get(pdf).invalidateCache();
}

void retireSignatures(Change &change, QPDF &pdf) {
    constexpr long long locks = an_read_only | an_locked | an_locked_contents;
    std::set<QPDFObjGen> gone;
    auto &form = QPDFAcroFormDocumentHelper::get(pdf);
    for (auto &field : signatures(pdf)) {
        gone.insert(field.getObjectHandle().getObjGen());
        for (auto &place : form.getAnnotationsForField(field)) {
            auto mark = place.getObjectHandle();
            gone.insert(mark.getObjGen());
            for (const auto *key : {"/FT", "/T", "/TU", "/TM", "/Ff", "/V", "/DV", "/DA", "/MK", "/A", "/AA", "/H",
                                    "/Parent", "/Kids", "/SV", "/Lock"}) {
                mark.removeKey(key);
            }
            mark.replaceKey("/Subtype", Object::newName("/Stamp"));
            // Nobody has to protect a picture. It can be deleted like any other.
            long long flags = 0;
            if (mark.getKey("/F").getValueAsInt(flags)) mark.replaceKey("/F", Object::newInteger(flags & ~locks));
        }
    }
    if (gone.empty()) return;
    change.losses.insert("signatures");
    prune(pdf, gone);
    auto root = pdf.getRoot();
    root.removeKey("/Perms");
    root.removeKey("/DSS");
    root.getKey("/AcroForm").removeKey("/SigFlags");
}

// MARK: Values

namespace {

/// One picture, or one for each state of a button.
void setLook(Change &change, Object place, const Object &look) {
    if (look.isNull()) return;
    auto looks = Object::newDictionary();
    if (look.isDictionary()) {
        auto states = Object::newDictionary();
        for (const auto &state : look.getKeys()) states.replaceKey(state, change.look(look.getKey(state)));
        looks.replaceKey("/N", states);
    } else {
        looks.replaceKey("/N", change.look(look));
    }
    place.replaceKey("/AP", looks);
}

void setField(Change &change, const Object &entry) {
    for (const auto &numbers : items(entry.getKey("/Objects"))) {
        auto field = object(change, numbers);
        // The same text a second time with fonts and colours, and the numbers of the chosen lines.
        field.removeKey("/RV");
        field.removeKey("/I");
        if (entry.hasKey("/Value")) {
            field.replaceKey("/V", entry.getKey("/Value"));
        } else {
            field.removeKey("/V");
        }
    }
}

} // namespace

void setFields(Change &change) {
    auto form = change.pdf->getRoot().getKey("/AcroForm");
    const auto fields = items(change.recipe.getKey("/Fields")), places = items(change.recipe.getKey("/Places"));
    if (!form.isDictionary() && !(fields.empty() && places.empty())) throw WrongRecipe();
    for (const auto &entry : fields) setField(change, entry);
    for (const auto &entry : places) {
        auto place = object(change, entry.getKey("/Object"));
        setLook(change, place, entry.getKey("/Look"));
        const auto state = entry.getKey("/State");
        if (state.isName()) place.replaceKey("/AS", state);
    }
    // Acrobat would show the values of the second form, which nobody has filled in.
    if (!fields.empty() && form.hasKey("/XFA")) {
        form.removeKey("/XFA");
        change.pdf->getRoot().removeKey("/NeedsRendering");
        change.losses.insert("xfa");
    }
    if (change.recipe.getKey("/Complete").isBool() && form.isDictionary()) form.removeKey("/NeedAppearances");
}

} // namespace omni
