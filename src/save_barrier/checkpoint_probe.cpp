#define NOMINMAX
#include "../common/pe_layout.hpp"
#include "../save_tool/win_support.hpp"
#include "checkpoint_parser_profiles.hpp"
#include "native_binding_profiles.hpp"

#include <cstdio>

namespace {

class DiskImage {
public:
    explicit DiskImage(const wchar_t* path) : file_(path, 2ULL * 1024 * 1024 * 1024) {
        constexpr std::uintptr_t header_base = 0x100000;
        const auto read_header = [&](std::uintptr_t address, void* output, std::size_t length) {
            return address >= header_base && copy_file(address - header_base, output, length);
        };
        pbz_save::require(pbz_compat::image_headers(header_base, read_header, image_),
                          "native-runtime-incompatible:PEImage");

        IMAGE_DOS_HEADER dos{};
        IMAGE_NT_HEADERS64 nt{};
        pbz_pe::SectionTable table;
        pbz_save::require(copy_file(0, &dos, sizeof(dos)) &&
                          copy_file(static_cast<std::size_t>(dos.e_lfanew), &nt, pbz_pe::header_prefix) &&
                          pbz_pe::section_table(nt, static_cast<std::uint32_t>(dos.e_lfanew), table) &&
                          nt.OptionalHeader.SizeOfHeaders <= file_.size(),
                          "native-runtime-incompatible:PEImage");
        headers_.resize(image_.sections.size());
        pbz_save::require(copy_file(table.offset, headers_.data(), table.readable),
                          "native-runtime-incompatible:PEImage");

        for (const auto& header : headers_) {
            if (!header.SizeOfRawData) continue;
            const std::size_t first = header.PointerToRawData;
            const std::size_t size = header.SizeOfRawData;
            pbz_save::require(first >= nt.OptionalHeader.SizeOfHeaders && first <= file_.size() &&
                              size <= file_.size() - first,
                              "native-runtime-incompatible:PESectionFileRange");
            for (const auto& previous : headers_) {
                if (&previous == &header) break;
                if (!previous.SizeOfRawData) continue;
                const std::size_t previous_first = previous.PointerToRawData;
                const std::size_t previous_end = previous_first + previous.SizeOfRawData;
                pbz_save::require(first >= previous_end || first + size <= previous_first,
                                  "native-runtime-incompatible:PESectionFileOverlap");
            }
        }

        // The disk bytes are unrelocated, so use the preferred base for the verifier's RVA arithmetic.
        pbz_save::require(image_.preferred_base <= std::numeric_limits<std::uintptr_t>::max() - image_.size,
                          "native-runtime-incompatible:PEImage");
        image_.base = static_cast<std::uintptr_t>(image_.preferred_base);
    }

    const pbz_compat::Image& image() const { return image_; }

    bool query(std::uintptr_t address, pbz_compat::Region& output) const {
        const auto index = section_index(address);
        if (index == image_.sections.size()) return false;
        const auto& section = image_.sections[index];
        // These are logical image permissions from the PE, not permissions on the read-only file view.
        DWORD protection = PAGE_NOACCESS;
        if (section.flags & IMAGE_SCN_MEM_EXECUTE) protection = PAGE_EXECUTE_READ;
        else if (section.flags & IMAGE_SCN_MEM_READ) protection = PAGE_READONLY;
        output = {image_.base + section.rva, section.size, image_.base, MEM_COMMIT, MEM_IMAGE, protection};
        return true;
    }

    bool read(std::uintptr_t address, void* output, std::size_t length) const {
        const auto index = section_index(address);
        if (index == image_.sections.size()) return false;
        const auto& section = image_.sections[index];
        const auto& header = headers_[index];
        const auto offset = address - image_.base - section.rva;
        if (length > section.size - offset) return false;

        // A section can contain zero-filled virtual data beyond its file-backed bytes.
        std::size_t backed = 0;
        if (offset < header.SizeOfRawData) {
            backed = (std::min)(length, header.SizeOfRawData - offset);
            if (!copy_file(static_cast<std::size_t>(header.PointerToRawData) + offset, output, backed)) return false;
        }
        std::memset(static_cast<unsigned char*>(output) + backed, 0, length - backed);
        return true;
    }

private:
    bool copy_file(std::size_t offset, void* output, std::size_t length) const {
        if (offset > file_.size() || length > file_.size() - offset) return false;
        std::memcpy(output, file_.data() + offset, length);
        return true;
    }

    std::size_t section_index(std::uintptr_t address) const {
        if (address >= image_.base) {
            const auto rva = address - image_.base;
            for (std::size_t index = 0; index < image_.sections.size(); ++index) {
                const auto& section = image_.sections[index];
                if (rva >= section.rva && rva - section.rva < section.size) return index;
            }
        }
        return image_.sections.size();
    }

    pbz_save::ReadOnlyFile file_;
    pbz_compat::Image image_;
    std::vector<IMAGE_SECTION_HEADER> headers_;
};

const char* verify_checkpoint(const DiskImage& disk) {
    const auto read = [&](std::uintptr_t address, void* output, std::size_t size) {
        return disk.read(address, output, size);
    };
    const auto query = [&](std::uintptr_t address, pbz_compat::Region& region) {
        return disk.query(address, region);
    };
    const pbz_bindings::Profile* profile = nullptr;
    pbz_compat::VerifiedIdentity identity;
    std::string reason;
    if (!pbz_bindings::select(disk.image(), profile, identity, false, [] { return false; }, read, query, reason)) {
        throw std::runtime_error(reason);
    }
    // Profiles using an empty wrapper already pin the parser in their mandatory windows.
    if (profile == &pbz_bindings::reference &&
        !pbz_compat::verify(disk.image(), &pbz_checkpoint_parsers::reference, 1, nullptr, 0, read, query, reason)) {
        throw std::runtime_error(reason);
    }
    return profile->id;
}

} // namespace

int wmain(int argc, wchar_t** argv) {
    if (argc != 2) {
        std::fputs("Usage: PBZCheckpointProbe.exe <PBZ.exe>\n", stderr);
        return 2;
    }
    try {
        const DiskImage disk(argv[1]);
        std::puts(verify_checkpoint(disk));
        return 0;
    } catch (const std::exception& error) {
        std::fprintf(stderr, "%s\n", error.what());
        return 1;
    }
}
