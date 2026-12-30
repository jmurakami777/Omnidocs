// Every text in a file that is not drawn on a page. After a redaction nobody may find the words in one of them.

#include "Support.hpp"

#include <qpdf/Buffer.hh>
#include <qpdf/JSON.hh>

#include <set>

using namespace omni;

namespace {

class Collector {
public:
    Collector(QpdfReceiver receiver, void *context) : receiver(receiver), context(context) {}

    void read(QPDF &pdf) {
        // Each of these objects stands on its own, so nothing is read twice.
        for (const auto &object : pdf.getAllObjects()) visit(object, "", 0);
        visit(pdf.getTrailer(), "", 0);
    }

private:
    /// Deeper than any real file. A damaged one must not fill the stack.
    static constexpr int maximumDepth = 100;

    QpdfReceiver receiver;
    void *context;

    void send(const std::string &key, const std::string &text) {
        if (text.empty()) return;
        auto json = JSON::makeDictionary();
        json.addDictionaryMember("key", JSON::makeString(cleaned(key.empty() ? key : key.substr(1))));
        json.addDictionaryMember("text", JSON::makeString(cleaned(text)));
        const auto line = json.unparse();
        if (!receiver(context, line.data(), line.size())) throw Stopped();
    }

    /// Nothing for data that nobody can read.
    static std::string unpacked(Object stream) {
        try {
            const auto data = stream.getStreamData(qpdf_dl_generalized);
            return std::string(reinterpret_cast<const char *>(data->getBuffer()), data->getSize());
        } catch (const QPDFExc &) {
            return "";
        }
    }

    void visit(const Object &object, const std::string &key, int depth) {
        if (depth > maximumDepth) return;
        if (object.isString()) {
            send(key, object.getUTF8Value());
        } else if (object.isArray()) {
            for (const auto &item : items(object)) {
                if (!item.isIndirect()) visit(item, key, depth + 1);
            }
        } else if (object.isDictionary()) {
            visitEntries(object, depth);
        } else if (object.isStream()) {
            const auto entries = object.getDict();
            visitEntries(entries, depth);
            // The data about the document, once more in XML.
            if (lookup(entries, "/Type").isNameAndEquals("/Metadata")) send("/Metadata", unpacked(object));
        }
    }

    void visitEntries(const Object &dictionary, int depth) {
        // Dates, fonts, colours, and the keys of a protection. No person has written them.
        static const std::set<std::string> ignored = {
            "/CharSet", "/CheckSum", "/CreationDate", "/DA", "/Encrypt", "/ID", "/Lang", "/Lookup", "/M", "/ModDate",
            "/NM", "/Ordering", "/Panose", "/Registry"
        };
        // A line in the table of contents has a title, too.
        const bool isBookmark = !lookup(dictionary, "/Parent").isNull();
        for (const auto &key : dictionary.getKeys()) {
            if (ignored.count(key) != 0) continue;
            const auto value = lookup(dictionary, key.c_str());
            if (!value.isIndirect()) visit(value, isBookmark && key == "/Title" ? "/Bookmark" : key, depth + 1);
        }
    }
};

} // namespace

QpdfResult cqpdf_texts(const char *path, const char *password, QpdfReceiver receiver, void *context) {
    return attempt([&] {
        const auto pdf = open(path, password);
        Collector(receiver, context).read(*pdf);
    });
}
