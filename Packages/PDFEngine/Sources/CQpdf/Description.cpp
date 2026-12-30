// Tells the app what a PDF contains: its pages, what somebody has put on them, and the fields of its form.

#include "Support.hpp"

#include <qpdf/JSON.hh>
#include <qpdf/QPDFAcroFormDocumentHelper.hh>
#include <qpdf/QPDFEmbeddedFileDocumentHelper.hh>
#include <qpdf/QPDFPageDocumentHelper.hh>

#include <cmath>
#include <map>
#include <utility>
#include <vector>

using namespace omni;

namespace {

using Object = QPDFObjectHandle;

/// Only short scripts are formats of a field.
constexpr size_t longestScript = 4000;

/// One JSON object. It gets only what the file says.
class Entry {
public:
    JSON json = JSON::makeDictionary();

    void add(const char *key, const JSON &value) { json.addDictionaryMember(key, value); }

    void flag(const char *key, bool value) {
        if (value) add(key, JSON::makeBool(true));
    }

    void integer(const char *key, long long value) {
        if (value != 0) add(key, JSON::makeInt(value));
    }

    void number(const char *key, const Object &value) {
        double number = 0;
        if (value.getValueAsNumber(number) && std::isfinite(number)) add(key, JSON::makeReal(number));
    }

    void text(const char *key, const std::string &value) {
        if (!value.empty()) add(key, JSON::makeString(cleaned(value)));
    }

    void text(const char *key, const Object &value) {
        if (value.isString()) text(key, value.getUTF8Value());
    }

    void name(const char *key, const Object &value) {
        if (value.isName()) add(key, JSON::makeString(plain(value)));
    }

    void numbers(const char *key, const Object &value) {
        if (value.isArray()) add(key, list(value));
    }

    static JSON list(const Object &array) {
        auto list = JSON::makeArray();
        for (const auto &item : items(array)) {
            double number = 0;
            const bool isNumber = item.getValueAsNumber(number) && std::isfinite(number);
            list.addArrayElement(JSON::makeReal(isNumber ? number : 0));
        }
        return list;
    }
};

JSON number(const Object &object) {
    auto list = JSON::makeArray();
    list.addArrayElement(JSON::makeInt(object.getObjectID()));
    list.addArrayElement(JSON::makeInt(object.getGeneration()));
    return list;
}

JSON area(const Object::Rectangle &area) { return Entry::list(Object::newArray(area)); }

/// A string or a stream.
std::string content(Object value) {
    if (value.isString()) return value.getUTF8Value();
    if (!value.isStream()) return "";
    const auto data = value.getStreamData(qpdf_dl_generalized);
    const std::string bytes(reinterpret_cast<const char *>(data->getBuffer()), data->getSize());
    return Object::newString(bytes).getUTF8Value();
}

JSON text(const Object &value) { return JSON::makeString(cleaned(content(value))); }

// MARK: Marks

/// Dashes, clouds, inner colours and so on. The app would lose them when it draws the mark again.
bool isSpecial(const Object &mark, const std::string &kind) {
    const auto style = lookup(mark.getKey("/BS"), "/S");
    const auto border = items(mark.getKey("/Border"));
    double turn = 0;
    return (style.isName() && !style.isNameAndEquals("/S")) || (border.size() > 3 && !items(border[3]).empty())
        || lookup(mark.getKey("/BE"), "/S").isNameAndEquals("/C")
        || (kind != "/Line" && !items(mark.getKey("/IC")).empty())
        || mark.hasKey("/CL") || (mark.getKey("/Rotate").getValueAsNumber(turn) && turn != 0);
}

void describeWidth(Entry &entry, const Object &mark) {
    const auto border = items(mark.getKey("/Border"));
    if (mark.getKey("/BS").isDictionary()) {
        entry.number("width", lookup(mark.getKey("/BS"), "/W"));
    } else if (border.size() > 2) {
        entry.number("width", border[2]);
    }
}

JSON describeMark(Object mark, int index, const std::string &kind) {
    Entry entry;
    entry.add("index", JSON::makeInt(index));
    entry.name("kind", mark.getKey("/Subtype"));
    entry.add("area", area(mark.getKey("/Rect").getArrayAsRectangle()));
    entry.number("flags", mark.getKey("/F"));
    entry.text("text", mark.getKey("/Contents"));
    entry.text("subject", mark.getKey("/Subj"));
    entry.numbers("color", mark.getKey("/C"));
    entry.number("opacity", mark.getKey("/CA"));
    entry.text("look", mark.getKey("/DA"));
    entry.numbers("quads", mark.getKey("/QuadPoints"));
    entry.numbers("line", mark.getKey("/L"));
    entry.flag("isReply", mark.hasKey("/IRT"));
    entry.flag("hasLook", lookup(mark.getKey("/AP"), "/N").isStream());
    entry.flag("isSpecial", isSpecial(mark, kind));
    describeWidth(entry, mark);
    const auto ends = items(mark.getKey("/LE"));
    if (ends.size() == 2) {
        entry.name("start", ends[0]);
        entry.name("end", ends[1]);
    }
    const auto strokes = mark.getKey("/InkList");
    if (strokes.isArray()) {
        auto list = JSON::makeArray();
        for (const auto &stroke : items(strokes)) list.addArrayElement(Entry::list(stroke));
        entry.add("strokes", list);
    }
    return entry.json;
}

// MARK: Fields

/// What the button is called when it is on. Empty when it has no pictures.
std::string onState(const Object &looks) {
    if (!looks.isDictionary()) return "";
    for (const auto &key : looks.getKeys()) {
        if (key != "/Off") return plain(Object::newName(key));
    }
    return "";
}

JSON describePlace(Object widget, const Object &field, int page, int index) {
    Entry entry;
    entry.add("object", number(widget));
    entry.add("page", JSON::makeInt(page));
    entry.add("index", JSON::makeInt(index));
    entry.add("area", area(widget.getKey("/Rect").getArrayAsRectangle()));
    entry.number("flags", widget.getKey("/F"));
    entry.name("state", widget.getKey("/AS"));
    const auto look = lookup(widget.getKey("/AP"), "/N");
    entry.text("on", onState(look));
    entry.flag("hasLook", look.isStream() || !onState(look).empty());
    if (!widget.isSameObjectAs(field)) entry.text("look", widget.getKey("/DA"));
    const auto design = widget.getKey("/MK");
    entry.number("turn", lookup(design, "/R"));
    entry.numbers("fill", lookup(design, "/BG"));
    entry.numbers("border", lookup(design, "/BC"));
    entry.text("symbol", lookup(design, "/CA"));
    describeWidth(entry, widget);
    entry.name("style", lookup(widget.getKey("/BS"), "/S"));
    return entry.json;
}

void describeValue(Entry &entry, const Object &value) {
    if (value.isName()) {
        entry.name("state", value);
    } else if (value.isArray()) {
        auto list = JSON::makeArray();
        for (const auto &item : items(value)) list.addArrayElement(text(item));
        entry.add("values", list);
    } else {
        entry.text("value", content(value));
    }
}

void describeOptions(Entry &entry, const Object &options) {
    if (!options.isArray()) return;
    auto list = JSON::makeArray();
    for (const auto &item : items(options)) {
        // The value that the file keeps, and the words that people read.
        const auto pair = items(item);
        auto option = JSON::makeArray();
        option.addArrayElement(text(pair.size() > 1 ? pair[0] : item));
        option.addArrayElement(text(pair.size() > 1 ? pair[1] : item));
        list.addArrayElement(option);
    }
    entry.add("options", list);
}

std::string script(const Object &actions, const char *key) {
    const auto text = content(lookup(lookup(actions, key), "/JS"));
    return text.size() > longestScript ? "" : text;
}

JSON describeField(QPDFFormFieldObjectHelper field, const JSON &places) {
    const auto object = field.getObjectHandle();
    Entry entry;
    entry.add("object", number(object));
    entry.add("name", JSON::makeString(cleaned(field.getFullyQualifiedName())));
    entry.text("title", object.getKey("/TU"));
    entry.name("type", field.getInheritableFieldValue("/FT"));
    entry.integer("flags", field.getFlags());
    describeValue(entry, field.getValue());
    entry.number("limit", field.getInheritableFieldValue("/MaxLen"));
    entry.integer("align", field.getQuadding());
    entry.text("look", field.getDefaultAppearance());
    describeOptions(entry, field.getInheritableFieldValue("/Opt"));
    const auto actions = field.getInheritableFieldValue("/AA");
    entry.text("format", script(actions, "/F"));
    entry.text("keys", script(actions, "/K"));
    entry.flag("isCalculated", !script(actions, "/C").empty());
    entry.add("places", places);
    return entry.json;
}

/// The fields in the order in which they come on the pages, each with all its places.
class Fields {
public:
    explicit Fields(QPDF &pdf) : form(pdf) {}

    void add(const Object &widget, int page, int index) {
        const auto field = owner(form.getFieldForAnnotation(widget));
        // Without a form nobody can fill in its fields.
        if (!field.getObjectHandle().isDictionary()) return;
        const auto [found, isNew] = indexes.try_emplace(field.getObjectHandle().getObjGen(), entries.size());
        if (isNew) entries.emplace_back(field, JSON::makeArray());
        entries[found->second].second.addArrayElement(describePlace(widget, field.getObjectHandle(), page, index));
    }

    template <typename Send> void sendAll(Send send) const {
        for (const auto &[field, places] : entries) send("field", describeField(field, places));
    }

private:
    QPDFAcroFormDocumentHelper form;
    std::map<QPDFObjGen, size_t> indexes;
    std::vector<std::pair<QPDFFormFieldObjectHelper, JSON>> entries;
};

// MARK: Pages

JSON describePage(QPDFPageObjectHelper page, int number, Fields &fields) {
    auto marks = JSON::makeArray();
    int index = 0;
    for (const auto &annotation : items(page.getObjectHandle().getKey("/Annots"))) {
        const auto place = index++;
        if (!annotation.isDictionary() || !annotation.getKey("/Subtype").isName()) continue;
        const auto kind = annotation.getKey("/Subtype").getName();
        if (kind == "/Widget") {
            if (annotation.isIndirect()) fields.add(annotation, number, place);
        } else if (kind != "/Popup" && kind != "/Link") {
            marks.addArrayElement(describeMark(annotation, place, kind));
        }
    }
    Entry entry;
    entry.add("area", area(visibleArea(page)));
    entry.integer("turn", turn(page));
    entry.add("marks", marks);
    return entry.json;
}

JSON describeFile(QPDF &pdf) {
    const auto root = pdf.getRoot();
    Entry entry;
    entry.flag("isSigned", !signatures(pdf).empty());
    entry.flag("hasXFA", !lookup(root.getKey("/AcroForm"), "/XFA").isNull());
    entry.flag("needsLooks", QPDFAcroFormDocumentHelper(pdf).getNeedAppearances());
    entry.integer("attachments", static_cast<long long>(QPDFEmbeddedFileDocumentHelper(pdf).getEmbeddedFiles().size()));
    return entry.json;
}

} // namespace

QpdfResult cqpdf_describe(const char *path, const char *password, QpdfReceiver receiver, void *context) {
    return attempt([&] {
        const auto pdf = open(path, password);
        const auto send = [&](const char *kind, const JSON &entry) {
            auto line = JSON::makeDictionary();
            line.addDictionaryMember(kind, entry);
            const auto text = line.unparse();
            if (!receiver(context, text.data(), text.size())) throw Stopped();
        };
        send("file", describeFile(*pdf));
        Fields fields(*pdf);
        int number = 0;
        for (const auto &page : QPDFPageDocumentHelper(*pdf).getAllPages()) {
            send("page", describePage(page, number++, fields));
        }
        fields.sendAll(send);
    });
}
