#include "Changing.hpp"

#include <qpdf/Buffer.hh>
#include <qpdf/QPDFAcroFormDocumentHelper.hh>
#include <qpdf/QPDFPageDocumentHelper.hh>

using namespace omni;

namespace omni {

size_t position(const Object &number, size_t count) {
    long long value = 0;
    if (!number.getValueAsInt(value) || value < 0 || static_cast<unsigned long long>(value) >= count) {
        throw WrongRecipe();
    }
    return static_cast<size_t>(value);
}

Object object(Change &change, const Object &numbers) {
    const auto parts = items(numbers);
    long long number = 0, generation = 0;
    if (parts.size() != 2 || !parts[0].getValueAsInt(number) || !parts[1].getValueAsInt(generation)
        || number < 1 || number > INT32_MAX || generation < 0 || generation > UINT16_MAX) {
        throw WrongRecipe();
    }
    const auto result = change.pdf->getObject(static_cast<int>(number), static_cast<int>(generation));
    if (!result.isDictionary()) throw WrongRecipe();
    return result;
}

Object Change::look(const Object &number) {
    const auto index = position(number, picturePages.size());
    const auto known = looks.find(index);
    if (known != looks.end()) return known->second;
    auto form = picturePages[index].getFormXObjectForPage(false);
    // In a group of its own, a highlight would not know the text under it.
    form.getDict().removeKey("/Group");
    const auto copy = pdf->copyForeignObject(form);
    looks.emplace(index, copy);
    return copy;
}

void flatten(Change &change) {
    const auto kind = change.recipe.getKey("/Flatten");
    if (!kind.isName()) return;
    const auto isField = [](const Object &mark) { return lookup(mark, "/Subtype").isNameAndEquals("/Widget"); };
    QPDFPageDocumentHelper document(*change.pdf);
    const auto pages = document.getAllPages();
    // qpdf flattens everything, so the rest is put aside in the meantime.
    std::vector<std::vector<Object>> others;
    for (const auto &item : pages) {
        auto page = item.getObjectHandle();
        std::vector<Object> fields, rest;
        for (const auto &mark : items(page.getKey("/Annots"))) {
            (kind.isNameAndEquals("/All") || isField(mark) ? fields : rest).push_back(mark);
        }
        page.replaceKey("/Annots", Object::newArray(fields));
        others.push_back(rest);
    }
    auto &form = QPDFAcroFormDocumentHelper::get(*change.pdf);
    // The app has drawn what was missing.
    if (form.hasAcroForm()) form.setNeedAppearances(false);
    form.invalidateCache();
    document.flattenAnnotations(0, an_invisible | an_hidden | an_no_view);
    for (size_t index = 0; index < pages.size(); ++index) {
        auto page = pages[index].getObjectHandle();
        // Links stay. A field without a picture is only an empty place, for example for a signature.
        for (const auto &mark : items(page.getKey("/Annots"))) {
            if (!isField(mark)) others[index].push_back(mark);
        }
        if (others[index].empty()) {
            page.removeKey("/Annots");
        } else {
            page.replaceKey("/Annots", Object::newArray(others[index]));
        }
    }
    change.pdf->getRoot().removeKey("/AcroForm");
}

namespace {

void openPictures(Change &change, QpdfBytes pictures) {
    if (pictures.count == 0) return;
    change.pictures = std::make_unique<QPDF>();
    change.pictures->setSuppressWarnings(true);
    change.pictures->processMemoryFile("pictures", static_cast<const char *>(pictures.bytes), pictures.count);
    change.picturePages = QPDFPageDocumentHelper(*change.pictures).getAllPages();
}

void openFiles(Change &change) {
    for (const auto &entry : items(change.recipe.getKey("/Files"))) {
        const auto path = lookup(entry, "/Path"), password = lookup(entry, "/Password");
        if (!path.isString()) throw WrongRecipe();
        const auto secret = password.isString() ? password.getStringValue() : "";
        change.files.push_back(open(path.getStringValue().c_str(), secret.c_str()));
    }
}

void changePages(Change &change) {
    const auto entries = items(change.recipe.getKey("/Pages"));
    const auto pages = arrangePages(change);
    for (size_t index = 0; index < pages.size(); ++index) changePage(change, pages[index], entries[index]);
}

void setDate(Change &change) {
    const auto date = change.recipe.getKey("/Date");
    auto info = change.pdf->getTrailer().getKey("/Info");
    if (date.isString() && info.isDictionary()) info.replaceKey("/ModDate", date);
}

} // namespace

} // namespace omni

QpdfResult cqpdf_change(
    const char *source, const char *password, QpdfBytes recipe, QpdfBytes pictures, const char *target,
    QpdfProgress progress, QpdfReceiver receiver, void *context
) {
    return attempt([&] {
        Change change;
        change.pdf = open(source, password);
        nameKeyLength(*change.pdf);
        change.recipe = Object::parse(std::string(static_cast<const char *>(recipe.bytes), recipe.count));
        if (!change.recipe.isDictionary()) throw WrongRecipe();
        openPictures(change, pictures);
        openFiles(change);
        retireSignatures(change, *change.pdf);
        setFields(change);
        changePages(change);
        flatten(change);
        setDate(change);
        write(*change.pdf, target, progress, context, [](QPDFWriter &writer) {
            // Packs only what is not packed yet: the new parts.
            writer.setCompressStreams(true);
            // The first version with colours that let something through.
            writer.setMinimumPDFVersion("1.4");
        });
        for (const auto &loss : change.losses) {
            if (!receiver(context, loss.data(), loss.size())) throw Stopped();
        }
    });
}
