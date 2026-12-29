// Takes the place of `qpdf/libqpdf/Pl_DCT.cc`, which needs a JPEG library. OmniDocs lets qpdf copy pictures as
// they are and never change them. If anything asks for it nevertheless, that is an error and not a wrong picture.

#include <qpdf/Pl_DCT.hh>

#include <stdexcept>

class Pl_DCT::Members {};

Pl_DCT::Pl_DCT(char const *identifier, Pipeline *next) : Pipeline(identifier, next) {}
Pl_DCT::Pl_DCT(
    char const *identifier, Pipeline *next, JDIMENSION, JDIMENSION, int, J_COLOR_SPACE, CompressConfig *
) : Pipeline(identifier, next) {}
Pl_DCT::~Pl_DCT() = default;

void Pl_DCT::write(unsigned char const *, size_t) { throw std::runtime_error("built without JPEG"); }
void Pl_DCT::finish() { throw std::runtime_error("built without JPEG"); }
void Pl_DCT::compress(void *) {}
void Pl_DCT::decompress(void *) {}

void Pl_DCT::setMemoryLimit(long) {}
void Pl_DCT::setScanLimit(int) {}
void Pl_DCT::setThrowOnCorruptData(bool) {}

std::unique_ptr<Pl_DCT::CompressConfig> Pl_DCT::make_compress_config(std::function<void(jpeg_compress_struct *)>) {
    return nullptr;
}
