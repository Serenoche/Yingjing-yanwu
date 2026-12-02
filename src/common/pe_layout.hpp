#pragma once
#include <windows.h>
#include <cstddef>
#include <cstdint>

namespace pbz_pe {
inline constexpr auto optional_offset=static_cast<std::uint32_t>(offsetof(IMAGE_NT_HEADERS64,OptionalHeader));
inline constexpr auto required_optional=static_cast<std::uint32_t>(offsetof(IMAGE_OPTIONAL_HEADER64,DataDirectory));
inline constexpr auto header_prefix=optional_offset+required_optional;
inline constexpr auto section_size=static_cast<std::uint32_t>(sizeof(IMAGE_SECTION_HEADER));
inline constexpr auto range_fields=static_cast<std::uint32_t>(offsetof(IMAGE_SECTION_HEADER,PointerToRelocations));

struct SectionTable {
    std::uint32_t offset=0,bytes=0,readable=0;
    bool clipped()const{return readable<bytes;}
};

inline bool section_table(const IMAGE_NT_HEADERS64& nt,std::uint32_t nt_offset,SectionTable& result){
    const auto optional_size=static_cast<std::uint32_t>(nt.FileHeader.SizeOfOptionalHeader);
    const auto count=static_cast<std::uint32_t>(nt.FileHeader.NumberOfSections);
    const auto headers=nt.OptionalHeader.SizeOfHeaders;
    if(optional_size<required_optional || !count || count>96 || nt_offset>headers
        || header_prefix>headers-nt_offset || optional_size>headers-nt_offset-optional_offset
        || nt.OptionalHeader.NumberOfRvaAndSizes>(optional_size-required_optional)/sizeof(IMAGE_DATA_DIRECTORY))return false;

    const auto offset=nt_offset+optional_offset+optional_size;
    const auto size=count*section_size;
    const auto available=headers-offset;
    // The last section's range fields can be present even when its trailing
    // metadata extends past the declared headers. Treat that tail as unknown.
    const auto readable=size<=available?size:size-section_size+range_fields;
    if(readable>available)return false;
    result={offset,size,readable};return true;
}
}
