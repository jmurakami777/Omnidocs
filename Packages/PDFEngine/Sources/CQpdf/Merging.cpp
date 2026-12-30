#include "Merging.hpp"

#include <qpdf/QPDFAcroFormDocumentHelper.hh>
#include <qpdf/QPDFEmbeddedFileDocumentHelper.hh>
#include <qpdf/QPDFPageDocumentHelper.hh>

namespace omni {

namespace {

void append(Object dictionary, const char *key, const std::vector<Object> &added) {
    if (added.empty()) return;
    auto all = items(dictionary.getKey(key));
    all.insert(all.end(), added.begin(), added.end());
    dictionary.replaceKey(key, Object::newArray(all));
}

/// What a field takes from its form has to be written into the field.
void settleField(Object field, const Object &form) {
    const auto look = form.getKey("/DA");
    long long alignment = 0;
    if (look.isString() && !field.hasKey("/DA")) field.replaceKey("/DA", Object::newString(look.getStringValue()));
    if (form.getKey("/Q").getValueAsInt(alignment) && !field.hasKey("/Q")) {
        field.replaceKey("/Q", Object::newInteger(alignment));
    }
}

/// Fonts with the same name are taken for the same font. Most forms use the names of Acrobat.
void adoptResources(Change &change, QPDF &file, Object resources, Object form) {
    if (!resources.isDictionary()) return;
    if (!resources.isIndirect()) resources = file.makeIndirectObject(resources);
    auto own = form.getKey("/DR");
    if (!own.isDictionary()) own = form.replaceKeyAndGetNew("/DR", Object::newDictionary());
    const auto copy = change.pdf->copyForeignObject(resources);
    for (const auto &kind : copy.getKeys()) {
        const auto entries = copy.getKey(kind);
        if (!entries.isDictionary()) continue;
        auto known = own.getKey(kind);
        if (!known.isDictionary()) known = own.replaceKeyAndGetNew(kind, Object::newDictionary());
        for (const auto &name : entries.getKeys()) {
            if (!known.hasKey(name)) known.replaceKey(name, entries.getKey(name));
        }
    }
}

void adoptForm(Change &change, QPDF &file) {
    const auto source = file.getRoot().getKey("/AcroForm");
    const auto fields = items(lookup(source, "/Fields"));
    if (fields.empty()) return;
    std::vector<Object> added;
    for (const auto &field : fields) {
        if (!field.isDictionary() || !field.isIndirect()) continue;
        added.push_back(change.pdf->copyForeignObject(field));
        settleField(added.back(), source);
    }
    auto &helper = QPDFAcroFormDocumentHelper::get(*change.pdf);
    helper.invalidateCache();
    // A second field with the same name gets another one. Otherwise both would always have the same value.
    helper.addAndRenameFormFields(added);
    adoptResources(change, file, source.getKey("/DR"), change.pdf->getRoot().getKey("/AcroForm"));
    bool needsLooks = false;
    if (source.getKey("/NeedAppearances").getValueAsBool(needsLooks) && needsLooks) helper.setNeedAppearances(true);
}

/// Layers that are hidden must not appear all of a sudden.
void adoptLayers(Change &change, QPDF &file) {
    auto source = file.getRoot().getKey("/OCProperties");
    if (!source.isDictionary()) return;
    if (!source.isIndirect()) source = file.makeIndirectObject(source);
    const auto added = change.pdf->copyForeignObject(source);
    auto root = change.pdf->getRoot();
    auto own = root.getKey("/OCProperties");
    if (!own.isDictionary()) {
        root.replaceKey("/OCProperties", added);
        return;
    }
    const auto state = lookup(added, "/D");
    auto shown = own.getKey("/D");
    if (!shown.isDictionary()) shown = own.replaceKeyAndGetNew("/D", Object::newDictionary());
    std::set<QPDFObjGen> on, off;
    for (const auto &layer : items(lookup(state, "/ON"))) on.insert(layer.getObjGen());
    for (const auto &layer : items(lookup(state, "/OFF"))) off.insert(layer.getObjGen());
    const bool startsHidden = lookup(state, "/BaseState").isNameAndEquals("/OFF");
    std::vector<Object> visible, hidden;
    for (const auto &layer : items(added.getKey("/OCGs"))) {
        const auto id = layer.getObjGen();
        (off.count(id) != 0 || (startsHidden && on.count(id) == 0) ? hidden : visible).push_back(layer);
    }
    append(own, "/OCGs", items(added.getKey("/OCGs")));
    append(shown, "/OFF", hidden);
    append(shown, "/ON", visible);
    append(shown, "/Order", items(lookup(state, "/Order")));
}

} // namespace

void pruneOthers(QPDF &pdf, const std::set<size_t> &pages) {
    const auto all = pdf.getAllPages();
    std::set<QPDFObjGen> gone;
    for (size_t index = 0; index < all.size(); ++index) {
        if (pages.count(index) != 0) continue;
        for (const auto &mark : items(all[index].getKey("/Annots"))) gone.insert(mark.getObjGen());
    }
    prune(pdf, gone);
}

std::vector<Bookmark> prepareFile(Change &change, QPDF &pdf, const std::set<size_t> &pages) {
    retireSignatures(change, pdf);
    if (QPDFEmbeddedFileDocumentHelper(pdf).hasEmbeddedFiles()) change.losses.insert("attachments");
    const auto root = pdf.getRoot();
    if (!lookup(root.getKey("/Names"), "/JavaScript").isNull()) change.losses.insert("scripts");
    if (root.getKey("/StructTreeRoot").isDictionary()) change.losses.insert("tags");
    if (!lookup(root.getKey("/AcroForm"), "/XFA").isNull()) change.losses.insert("xfa");
    Targets targets(pdf);
    auto table = readBookmarks(pdf, targets);
    const auto all = pdf.getAllPages();
    for (const auto number : pages) {
        auto page = all[number];
        // Numbers of a description for screen readers that does not come along.
        page.removeKey("/StructParents");
        page.removeKey("/B");
        for (auto mark : items(page.getKey("/Annots"))) {
            if (!mark.isDictionary()) continue;
            mark.removeKey("/StructParent");
            if (mark.getKey("/Subtype").isNameAndEquals("/Link")) targets.settle(mark);
        }
    }
    pruneOthers(pdf, pages);
    if (pages.size() < all.size()) {
        std::vector<QPDFPageObjectHelper> left;
        for (const auto number : pages) left.emplace_back(all[number]);
        removeUnused(pdf, left, false);
    }
    return table;
}

void adoptFile(Change &change, QPDF &file) {
    adoptForm(change, file);
    adoptLayers(change, file);
}

} // namespace omni
