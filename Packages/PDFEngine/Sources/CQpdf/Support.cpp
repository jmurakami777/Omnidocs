#include "Support.hpp"

#include <qpdf/QUtil.hh>

namespace omni {

namespace {

std::unique_ptr<QPDF> openOnce(const char *path, const std::string &password) {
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
    entries.replaceKey("/Length", QPDFObjectHandle::newInteger(length));
}

std::string cleaned(const std::string &text) {
    bool isLong = false, isUTF8 = false, isUTF16 = false;
    QUtil::analyze_encoding(text, isLong, isUTF8, isUTF16);
    return !isLong || isUTF8 ? text : QUtil::pdf_doc_to_utf8(text);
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
