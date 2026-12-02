#pragma once
#include "native_compat_profile.hpp"
#include "native_legacy_301524.hpp"
#include "native_steam_304629.hpp"
#include "provider_identity.hpp"

namespace pbz_bindings {
struct ManagerLayout {
    std::size_t readable_size = 0x660;
    std::size_t raw_state = 0x3D0;
    std::size_t callback_nesting = 0x3D4;
    std::size_t veto_map = 0x3E8;
    std::size_t retry_flag = 0x438;
    std::size_t pending_save = 0x450;
    std::size_t pending_callbacks = 0x510;
    std::size_t dispatch_flag = 0x558;
    std::size_t in_flight_callbacks = 0x560;
    std::size_t force_flag = 0x591;
    std::size_t in_flight_semantic = 0x592;
    std::size_t retry_deadline = 0x650;
    std::size_t retry_count = 0x658;
};

struct Profile {
    const char* id;
    const pbz_compat::Window* windows;std::size_t window_count;
    const pbz_compat::Span* spans;std::size_t span_count;
    std::uint32_t json_rva,sync_rva,write_rva;
    std::uint32_t free_rva,advanced_rva,constructor_rva,copy_rva,release_rva,remove_rva,parser_rva;
    pbz_provider::Layout provider;
    const pbz_compat::Window (*eligibility)[4];
    bool eligibility_veto_mode_argument;
    ManagerLayout manager;
};
inline const Profile reference={
    "reference-302256",pbz_compat_profile::mandatory,std::size(pbz_compat_profile::mandatory),
    pbz_compat_profile::provider_spans,std::size(pbz_compat_profile::provider_spans),
    0x06B6F150,0x06B710B0,0x06B730B0,0x012E0AF0,0x06B66760,0x024D2AA0,
    0x06B5E620,0x0126EC80,0x06B6CAC0,0,pbz_provider::default_layout,&pbz_compat_profile::eligibility,false,{}
};
inline const Profile legacy=[](){
    pbz_provider::Layout provider;
    provider.cache_rva=0x0DF9E370;provider.platform_global_rva=0x0DF46340;
    provider.platform_vtable_rva=0;provider.windows_vtable_rva=0;
    provider.windows_getter_rva=0x04794490;provider.windows_provider_rva=0x0DF759B0;
    provider.windows_loaded_rva=0x0DF759B8;
    provider.save_object_rva=0;provider.save_vtable_rva=0;provider.direct_getter_rva=0;
    provider.static_object_thunk_rva=0;provider.cache_getter_rva=0x04826820;
    provider.path_getter_rva=0x04820DA0;provider.effective_directory_rva=0;
    provider.discover_tables_from_getters=true;provider.read_only_cache_snapshots=true;
    provider.allow_heap_cached_provider=true;
    return Profile{"legacy-301524",pbz_legacy_301524::mandatory,std::size(pbz_legacy_301524::mandatory),
        pbz_legacy_301524::provider_spans,std::size(pbz_legacy_301524::provider_spans),
        0x06B28570,0x06B2A4D0,0x06B2C4D0,0x012E1930,0x06B1FB80,0,
        0x06B17A20,0x0126FC00,0x06B25EE0,0x024D8550,provider,nullptr,false,{}};
}();
inline const Profile steam_304629 = []() {
    auto provider = legacy.provider;
    provider.cache_rva = 0x0E00DD30;
    provider.platform_global_rva = 0x0DFB5540;
    provider.windows_getter_rva = 0x0479B900;
    provider.windows_provider_rva = 0x0DFE4C30;
    provider.windows_loaded_rva = 0x0DFE4C38;
    provider.cache_getter_rva = 0x0483CBB0;
    provider.path_getter_rva = 0x04837100;
    // This build adds a 0x20-byte member before the native queue state.
    ManagerLayout manager;
    manager.readable_size = 0x680;
    manager.raw_state = 0x3F0;
    manager.callback_nesting = 0x3F4;
    manager.veto_map = 0x408;
    manager.retry_flag = 0x458;
    manager.pending_save = 0x470;
    manager.pending_callbacks = 0x530;
    manager.dispatch_flag = 0x578;
    manager.in_flight_callbacks = 0x580;
    manager.force_flag = 0x5B1;
    manager.in_flight_semantic = 0x5B2;
    manager.retry_deadline = 0x670;
    manager.retry_count = 0x678;
    return Profile{"steam-304629", pbz_steam_304629::mandatory, std::size(pbz_steam_304629::mandatory),
        pbz_steam_304629::provider_spans, std::size(pbz_steam_304629::provider_spans),
        0x06B7CA40, 0x06B7E900, 0x06B80910, 0x012E33F0, 0x06B73F50, 0,
        0x06B6BCA0, 0x01271800, 0x06B7A3C0, 0x024DA9A0, provider, &pbz_steam_304629::eligibility, true, manager};
}();

// Selection is based on the actual interfaces, never a version/whole-file hash.
// Once armed, retain the exact admitted profile and prove our own entry patches.
template<typename Read,typename Query,typename OwnPatchProof>
bool select(const pbz_compat::Image& image,const Profile*& active,pbz_compat::VerifiedIdentity& verified,
    bool armed,OwnPatchProof owned_patches,Read read,Query query,std::string& reason) {
    if(armed) {
        if(!active || !verified.matches(image)){reason="native-runtime-incompatible:ArmedImageIdentity";return false;}
        return pbz_compat::admit(image,active->windows,active->window_count,active->spans,active->span_count,
            verified,true,owned_patches,read,query,reason);
    }
    active=nullptr;
    const Profile* profiles[]={&reference,&legacy,&steam_304629};
    for(const auto* profile:profiles) {
        if(pbz_compat::admit(image,profile->windows,profile->window_count,profile->spans,profile->span_count,
            verified,false,owned_patches,read,query,reason)) {
            active=profile;reason.clear();return true;
        }
    }
    return false;
}
inline pbz_provider::Layout admitted_provider(const Profile& profile,std::uint32_t image_size) {
    auto layout=profile.provider;layout.image_size=image_size;layout.caller_verified_code=true;return layout;
}
} // namespace pbz_bindings
