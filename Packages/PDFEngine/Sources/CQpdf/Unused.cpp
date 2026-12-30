// Pages often share one list of everything that they show. So a page that stays can keep the pictures of a page that
// is gone or blacked out in the file, although nobody sees them there. qpdf has a function for this, but it leaves a
// page alone as soon as it finds a mistake in it, and it does not look at patterns.

#include "Changing.hpp"

namespace omni {

namespace {

using Names = std::set<std::string>;

/// The lists in which a page gives names to what it shows. "/ColorSpace" is not one of them: some of its entries are
/// used without being named.
constexpr const char *lists[] = {"/XObject", "/Pattern", "/Properties", "/Shading", "/ExtGState", "/Font"};

int digit(char letter) {
    if (letter >= '0' && letter <= '9') return letter - '0';
    if (letter >= 'A' && letter <= 'F') return letter - 'A' + 10;
    if (letter >= 'a' && letter <= 'f') return letter - 'a' + 10;
    return -1;
}

/// "/A#20B" is the name "/A B".
std::string decoded(const std::string &name) {
    std::string result;
    for (size_t index = 0; index < name.size(); ++index) {
        const int high = name[index] == '#' && index + 2 < name.size() ? digit(name[index + 1]) : -1;
        const int low = high < 0 ? -1 : digit(name[index + 2]);
        if (low < 0) {
            result += name[index];
        } else {
            result += static_cast<char>(high * 16 + low);
            index += 2;
        }
    }
    return result;
}

/// Everything that looks like a name, also in texts and in damaged places. One too many does no harm to the page.
void addNames(const std::string &text, Names &names) {
    static const std::string others("\0\t\n\f\r ()<>[]{}/%", 16);
    for (size_t start = text.find('/'); start != std::string::npos; start = text.find('/', start + 1)) {
        const auto end = text.find_first_of(others, start + 1);
        const auto name = text.substr(start, end == std::string::npos ? end : end - start);
        names.insert(name);
        names.insert(decoded(name));
    }
}

/// Something with contents: a page, a form, a pattern, a mask, or a font whose letters are drawings.
struct Part {
    /// Where it was found.
    std::string key;
    /// The dictionary with its own list, if it has one.
    Object holder;
    std::vector<Object> contents;
    /// Several pages can show the same part. Pages have no number here, because each of them counts.
    QPDFObjGen number = QPDFObjGen();

    bool hasList() const { return lookup(holder, "/Resources").isDictionary(); }

    /// False when a part of the contents is damaged.
    bool read(Names &names) const {
        bool isComplete = true;
        for (const auto &stream : contents) {
            std::string text;
            isComplete = unpack(stream, text) && isComplete;
            addNames(text, names);
        }
        return isComplete;
    }
};

std::vector<Object> values(const Object &dictionary) {
    std::vector<Object> result;
    if (!dictionary.isDictionary()) return result;
    for (const auto &key : dictionary.getKeys()) result.push_back(dictionary.getKey(key));
    return result;
}

/// The parts among the entries of a list that the contents name.
std::vector<Part> parts(const Object &resources, const Names &names) {
    std::vector<Part> result;
    const auto add = [&](const std::string &key, const Object &stream) {
        if (stream.isStream()) result.push_back({key, stream.getDict(), {stream}, stream.getObjGen()});
    };
    for (const std::string list : {"/XObject", "/Pattern", "/ExtGState", "/Font"}) {
        const auto entries = lookup(resources, list.c_str());
        if (!entries.isDictionary()) continue;
        for (const auto &name : entries.getKeys()) {
            if (names.count(name) == 0) continue;
            const auto entry = entries.getKey(name);
            const auto key = list + name;
            if (list == "/ExtGState") {
                add(key, lookup(lookup(entry, "/SMask"), "/G"));
            } else if (list == "/Font") {
                if (!lookup(entry, "/Subtype").isNameAndEquals("/Type3")) continue;
                result.push_back({key, entry, values(entry.getKey("/CharProcs")), entry.getObjGen()});
            } else if (list == "/Pattern" || (entry.isStream()
                                              && entry.getDict().getKey("/Subtype").isNameAndEquals("/Form"))) {
                add(key, entry);
            }
        }
    }
    return result;
}

class Cleaner {
public:
    explicit Cleaner(bool isStrict) : isStrict(isStrict) {}

    void clean(QPDFPageObjectHelper page) {
        const auto entries = page.getObjectHandle();
        const auto contents = entries.getKey("/Contents");
        waiting.push_back({"", entries, contents.isArray() ? items(contents) : std::vector<Object>{contents}});
        for (const auto &mark : items(entries.getKey("/Annots"))) {
            for (const auto &look : values(lookup(mark, "/AP"))) {
                // One picture, or one for each state of a button.
                for (const auto &stream : look.isStream() ? std::vector<Object>{look} : values(look)) {
                    if (stream.isStream()) waiting.push_back({"", stream.getDict(), {stream}, stream.getObjGen()});
                }
            }
        }
        while (!waiting.empty()) {
            const auto part = waiting.back();
            waiting.pop_back();
            if (part.hasList() && (!part.number.isIndirect() || seen.insert(part.number).second)) clean(part);
        }
    }

private:
    const bool isStrict;
    std::vector<Part> waiting;
    std::set<QPDFObjGen> seen;

    void clean(const Part &part) {
        auto old = part.holder.getKey("/Resources");
        Names names, asked;
        bool isComplete = part.read(names);
        // Old files have forms without a list. Their names mean the entries in the list of the page.
        for (bool goesOn = true; goesOn;) {
            goesOn = false;
            for (const auto &inner : parts(old, names)) {
                if (inner.hasList() || !asked.insert(inner.key).second) continue;
                isComplete = inner.read(names) && isComplete;
                goesOn = true;
            }
        }
        // Nobody knows what a damaged page would like to show.
        if (!isComplete && !isStrict) return;
        // Other pages can use the same lists.
        auto fresh = old.shallowCopy();
        for (const auto *list : lists) {
            const auto entries = old.getKey(list);
            if (!entries.isDictionary()) continue;
            auto left = Object::newDictionary();
            for (const auto &name : entries.getKeys()) {
                if (names.count(name) != 0) left.replaceKey(name, entries.getKey(name));
            }
            fresh.replaceKey(list, left);
        }
        auto holder = part.holder;
        holder.replaceKey("/Resources", fresh);
        for (const auto &inner : parts(old, names)) waiting.push_back(inner);
    }
};

} // namespace

void removeUnused(QPDF &pdf, const std::vector<QPDFPageObjectHelper> &pages, bool isStrict) {
    pdf.pushInheritedAttributesToPage();
    auto form = lookup(pdf.getRoot(), "/AcroForm");
    auto defaults = lookup(form, "/DR");
    if (defaults.isDictionary()) {
        // A form needs fonts for its answers. Some files give it the list of a page.
        auto left = defaults.shallowCopy();
        for (const auto *key : {"/XObject", "/Pattern", "/Properties", "/Shading"}) left.removeKey(key);
        form.replaceKey("/DR", left);
    }
    Cleaner cleaner(isStrict);
    for (const auto &page : pages) cleaner.clean(page);
}

} // namespace omni
