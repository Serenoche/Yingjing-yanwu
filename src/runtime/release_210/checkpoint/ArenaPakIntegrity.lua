local Integrity = {}
local K = {
    0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,
    0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
    0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,
    0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
    0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,
    0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
    0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,
    0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2,
}
local MASK=0xffffffff
local function rotate(x,n) return (x >> n) | ((x << (32-n)) & MASK) end
function Integrity.sha256(data)
    local length=#data
    data=data.."\128"..string.rep("\0",(55-length)%64)..string.pack(">I8",length*8)
    local h={0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19}
    local w={}
    for pos=1,#data,64 do
        for i=1,16 do w[i]=string.unpack(">I4",data,pos+4*(i-1)) end
        for i=17,64 do
            local x,y=w[i-15],w[i-2]
            w[i]=(w[i-16]+(rotate(x,7)~rotate(x,18)~(x>>3))+w[i-7]+(rotate(y,17)~rotate(y,19)~(y>>10))) & MASK
        end
        local a,b,c,d,e,f,g,z=table.unpack(h)
        for i=1,64 do
            local t1=z+(rotate(e,6)~rotate(e,11)~rotate(e,25))+((e&f)~((~e)&g))+K[i]+w[i]
            local t2=(rotate(a,2)~rotate(a,13)~rotate(a,22))+((a&b)~(a&c)~(b&c))
            z,g,f,e,d,c,b,a=g,f,e,(d+t1)&MASK,c,b,a,(t1+t2)&MASK
        end
        for i,v in ipairs({a,b,c,d,e,f,g,z}) do h[i]=(h[i]+v)&MASK end
    end
    return ("%08x"):rep(8):format(table.unpack(h))
end

-- BEGIN GENERATED FILE IDENTITIES
Integrity.files={
    ["PBZArenaCore.pak"]={98,"b112f1d2bb70a93c0e407d0bb8873d9c7337d9d761d86f7bc94bbed2a132ce09"},
    ["PBZArenaCore.ucas"]={161360,"de5920737e7ba7716c5141975f5e4f06b5decab716d9f1e24009943c0f22157f"},
    ["PBZArenaCore.utoc"]={2671,"bf8bca7ce251c355850fb57fce65ae35f91f1a1c7caf35e2c489367344a71c57"},
    ["PBZArenaHudDataR4.pak"]={110,"bb802cbff896d34d734bdae7bb684079901b015612b3adfbe99e39892cd9b499"},
    ["PBZArenaHudDataR4.ucas"]={92304,"90d306fa54f5bb58fdcf81547c4248c9fc408fea517a8305411fa1339c1943b3"},
    ["PBZArenaHudDataR4.utoc"]={393,"d33133adb58a525cab6b917cec319835e8b0a0b77de696ab224a0ec43c281989"},
    ["PBZArenaStatusHudR4.pak"]={110,"bb802cbff896d34d734bdae7bb684079901b015612b3adfbe99e39892cd9b499"},
    ["PBZArenaStatusHudR4.ucas"]={63328,"8d39f888d39b9456703513b7e8b627f98441746dc3d21f043662b6c78e4558f7"},
    ["PBZArenaStatusHudR4.utoc"]={389,"f82d27eecc477e77ac0b8839a48b7bfd5d9967bbabc1ec50d1e03d65909dd5cf"},
}
-- END GENERATED FILE IDENTITIES

function Integrity.check(path,name)
    local expected=assert(Integrity.files[name])
    local file=io.open(path,"rb")
    if not file then return false,"缺失或已禁用" end
    local data=file:read(expected[1]+1)
    file:close()
    if not data or #data~=expected[1] then return false,"大小不符" end
    if Integrity.sha256(data)~=expected[2] then return false,"内容校验失败" end
    return true
end
return Integrity
