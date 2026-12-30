#include "Support.hpp"

#include <qpdf/Pipeline.hh>
#include <qpdf/Pl_Flate.hh>
#include <qpdf/Pl_RunLength.hh>
#include <qpdf/QPDFAcroFormDocumentHelper.hh>
#include <qpdf/QUtil.hh>

#include <algorithm>
#include <stdexcept>

namespace omni {

namespace {

/// No real page or list is as long as this, but a small file can say that it is much longer.
constexpr size_t longest = 256 << 20;

class Text : public Pipeline {
public:
    explicit Text(std::string &text) : Pipeline("text", nullptr), text(text) {}

    void write(const unsigned char *data, size_t length) override {
        if (length > longest - text.size()) throw std::length_error("text");
        text.append(reinterpret_cast<const char *>(data), length);
    }

    void finish() override {}

private:
    std::string &text;
};

std::unique_ptr<QPDF> openOnce(const char *path, const std::string &password) {
    // For everything that qpdf unpacks by itself.
    static const bool isLimited = [] {
        Pl_Flate::memory_limit(longest);
        Pl_RunLength::setMemoryLimit(longest);
        return true;
    }();
    static_cast<void>(isLimited);
    auto pdf = std::make_unique<QPDF>();
    pdf->setSuppressWarnings(true);
    pdf->processFile(path, password.c_str());
    return pdf;
}

} // namespace

std::unique_ptr<QPDF> open(const char *path, const char *password) {
    const auto passwords = QUtil::possible_repaired_encodings(password);
    for (size_t index = 0; index + 1 < passwords.size(); ++index) {
        try {
            return openOnce(path, passwords[index]);
        } catch (const QPDFExc &error) {
            if (error.getErrorCode() != qpdf_e_password) throw;
        }
    }
    return openOnce(path, passwords.back());
}

void nameKeyLength(QPDF &pdf) {
    auto entries = pdf.getTrailer().getKey("/Encrypt");
    if (!entries.isDictionary()) return;
    const auto length = static_cast<long long>(pdf.getEncryptionKey().size()) * 8;
    entries.replaceKey("/Length", Object::newInteger(length));
}

std::string cleaned(const std::string &text) {
    bool isLong = false, isUTF8 = false, isUTF16 = false;
    QUtil::analyze_encoding(text, isLong, isUTF8, isUTF16);
    return !isLong || isUTF8 ? text : QUtil::pdf_doc_to_utf8(text);
}

Object lookup(const Object &dictionary, const char *key) {
    return dictionary.isDictionary() ? dictionary.getKey(key) : Object::newNull();
}

std::vector<Object> items(const Object &array) {
    return array.isArray() ? array.getArrayAsVector() : std::vector<Object>();
}

bool unpack(Object stream, std::string &text) {
    if (!stream.isStream()) return stream.isNull();
    try {
        Text pipeline(text);
        bool isUnpacked = false;
        return stream.pipeStreamData(&pipeline, &isUnpacked, 0, qpdf_dl_generalized, true) && isUnpacked;
    } catch (const std::bad_alloc &) {
        throw;
    } catch (const std::exception &) {
        return false;
    }
}

std::string plain(const Object &name) {
    return name.isName() ? Object::newName(name.getName()).unparse().substr(1) : "";
}

Object::Rectangle visibleArea(QPDFPageObjectHelper page) {
    auto whole = page.getMediaBox().getArrayAsRectangle();
    // American letter paper, as other readers do it for a page without a size.
    if (whole.urx <= whole.llx || whole.ury <= whole.lly) whole = {0, 0, 612, 792};
    const auto part = page.getCropBox().getArrayAsRectangle();
    const Object::Rectangle visible(
        std::max(whole.llx, part.llx), std::max(whole.lly, part.lly),
        std::min(whole.urx, part.urx), std::min(whole.ury, part.ury)
    );
    return visible.urx > visible.llx && visible.ury > visible.lly ? visible : whole;
}

int turn(QPDFPageObjectHelper page) {
    long long degrees = 0;
    if (!page.getAttribute("/Rotate", false).getValueAsInt(degrees) || degrees % 90 != 0) return 0;
    return static_cast<int>((degrees % 360 + 360) % 360);
}

QPDFFormFieldObjectHelper owner(QPDFFormFieldObjectHelper field) {
    // No form is nested as deep as this. A damaged file could lead in a circle.
    for (int depth = 0; depth < 100; ++depth) {
        const auto parent = lookup(field.getObjectHandle(), "/Parent");
        if (lookup(field.getObjectHandle(), "/T").isString() || !parent.isDictionary()) break;
        field = QPDFFormFieldObjectHelper(parent);
    }
    return field;
}

std::vector<QPDFFormFieldObjectHelper> signatures(QPDF &pdf) {
    std::vector<QPDFFormFieldObjectHelper> result;
    for (auto &field : QPDFAcroFormDocumentHelper(pdf).getFormFields()) {
        if (field.getFieldType() == "/Sig" && field.getValue().isDictionary()) result.push_back(field);
    }
    return result;
}

QpdfResult result(const QPDFExc &error) {
    switch (error.getErrorCode()) {
    case qpdf_e_password: return QpdfResultWrongPassword;
    case qpdf_e_unsupported: return QpdfResultUnsupported;
    case qpdf_e_system: return QpdfResultCannotRead;
    default: return QpdfResultDamaged;
    }
}

} // namespace omni
