#pragma once
#include "native_compat.hpp"

// Steam CL-304629_JKS-17496 (Build 26936481), verified from the installed PE.
// The JSON parser accepts a zero-initialized wrapper and borrows its FString input.
namespace pbz_steam_304629 {
inline constexpr pbz_compat::Window mandatory[] = {
    {"JsonSaveToDisk",0x06B7CA40,512,pbz_compat::Kind::code,"a070011a024eef1b182245a3a679e41ca8cb5b5e55ff3abd3d3ea1432d9fd439",nullptr,0},
    {"SyncAdvancedToMaster",0x06B7E900,421,pbz_compat::Kind::code,"0ee4ecd5c490fd7a545814ec462dee34c2611b630dd577fa9e36e7eef5eb580a",nullptr,0},
    {"WriteMasterToDisk",0x06B80910,512,pbz_compat::Kind::code,"5ce0f05fa3e0ad550740132eeb3d62dae601e0359c4143d0cbc6c8211cc8a39a",nullptr,0},
    {"NativeFree",0x012E33F0,52,pbz_compat::Kind::code,"5fea0c4dd553f360ee69bf735305a9d4fe9184c820ec7aeff53abcbc39e70529",nullptr,0},
    {"LoadAdvanced",0x06B73F50,512,pbz_compat::Kind::code,"b1f1f58616e0b6b5f49f3d896d84df7b96c23745d3ed69984a960a2cb1b1be60",nullptr,0},
    {"CopyJson",0x06B6BCA0,576,pbz_compat::Kind::code,"ce91e9735bcf019401508809708b1688a3982e03b78754676430aa90f921bcc3",nullptr,0},
    {"ReleaseShared",0x01271800,72,pbz_compat::Kind::code,"7defe80d157d1f0179fbe7d61fc1a4ac76d32fd94f4aaaf704eebb855fc4f41b",nullptr,0},
    {"RemoveSummary",0x06B7A3C0,349,pbz_compat::Kind::code,"f3074d1ff8e7956c7752358506a309ef40f45c1b8e5b1612f929db30a95e6990",nullptr,0},
    {"SummaryNameHash",0x0127E110,108,pbz_compat::Kind::code,"96708dcf5066fd8de431f05178d72c9a580795e7bc98132d351a09280dc68d77",nullptr,0},
    {"ManagerSummaryRemovalCaller",0x06B7A2FA,15,pbz_compat::Kind::code,"c89322c734be575a061efcfbd47bc610ac866b1e86dd6895250b133be754ea84",nullptr,0},
    {"SavePendingLayout",0x06B6A309,64,pbz_compat::Kind::code,"b964ff5593469f24735996837172b839d322a7276cf77cdd7c49b176aa823d53",nullptr,0},
    {"SaveCallbackLayout",0x06B6D75F,160,pbz_compat::Kind::code,"7bbe388187a27be8d4844d3ffb0059b8d66e69955bbac7fcd27ae6b90c9a6a38",nullptr,0},
    {"SaveForceLayout",0x06B6D8E9,38,pbz_compat::Kind::code,"ca15788721061f26ae957fa040cc5b6949700512e03232379d12f01d9969234c",nullptr,0},
    {"SaveRetryLayout",0x06B6DAB3,64,pbz_compat::Kind::code,"f301a42c137ab00df36c9c78a42a94b168c89391d82944f391681a86f1ee3ec4",nullptr,0},
    {"SaveVetoLayout",0x06B6D252,32,pbz_compat::Kind::code,"9ac16e1032600240224e32bdb335eb951bb4e98da928fb2a10a2c5963aa5de9b",nullptr,0},
    {"JsonObjectFromString",0x024DA9A0,265,pbz_compat::Kind::code,"ae15dcee26ee09eb42d31f3e512ee0ebd87c8ca9dd8c582eca9bd78a39c4eda3",nullptr,0},
    {"ParserReaderFactory",0x01498240,128,pbz_compat::Kind::code,"28c4fcacc202a8261c53770b1bd4cc2f04ce4ebb717612a575418ad4eaf69e70",nullptr,0},
    {"ParserDeserializer",0x0146B960,128,pbz_compat::Kind::code,"c073271ebddc2e840c74af088d4d8ba3abcb25298e4eb8f43fdc48b6247fb55e",nullptr,0},
    {"ParserSharedAssignment",0x0147C5D0,96,pbz_compat::Kind::code,"c01bd310dcd5cc5cf634c02558aba6da294ec2ab765a5df1a72c6fffc47b8aee",nullptr,0},
    {"ProviderGetPath",0x04837100,512,pbz_compat::Kind::code,"a553640ea2193a3482b33ca0c06145f17bce41de7ba2bfc9c18f1910a7afea4c",nullptr,0},
    {"ProviderCacheGetter",0x0483CBB0,267,pbz_compat::Kind::code,"c1688c954a1665189a00c37d1b80587dfa99e816125ba1d148cba9567509a446",nullptr,0},
    {"WindowsProviderGetter",0x0479B900,256,pbz_compat::Kind::code,"99175a2fbaef6409505539fa90533288e2dc8686963e9ac60ac2d4cb567887e4",nullptr,0},
    {"PlatformFeaturesSingletonGetter",0x03F75930,128,pbz_compat::Kind::code,"a6fed58c00e6e3e560645ce473753989999891764254213b77c7eb9d841b9f41",nullptr,0},
};
inline constexpr pbz_compat::Window eligibility[] = {
    {"EligibilityCanSave",0x06B6ADC0,647,pbz_compat::Kind::code,"896f0faadad048e76a3b08ffb739285eae2f86486e52816c7ca2e1809fff5436",nullptr,0},
    {"EligibilityExecute",0x06593000,105,pbz_compat::Kind::code,"365280f9db6b76afb7f87568bbf84a335ed4a3522bb4740c00f2009995ab4747",nullptr,0},
    {"EligibilityGetter",0x06591AB0,174,pbz_compat::Kind::code,"4edd0f6a64182720a81e204be7af95ea124c4d2476516a91a20ba3aa5abd299f",nullptr,0},
    {"EligibilityImplements",0x0153E900,146,pbz_compat::Kind::code,"f82abf9ade3f05e7fbcde56978b521e9b35a1301f28f4e77f82b8bdfc8479ceb",nullptr,0},
};
inline constexpr pbz_compat::Span provider_spans[] = {
    {"ProviderCacheRange",0x0E00DD30,192,pbz_compat::Kind::mutable_data},
    {"ProviderPlatformPointer",0x0DFB5540,8,pbz_compat::Kind::mutable_data},
    {"ProviderWindowsCache",0x0DFE4C30,16,pbz_compat::Kind::mutable_data},
};
} // namespace pbz_steam_304629
