--=============================================================
-- Hybrid :: Offset Diagnostic
-- Run this, paste the full output.
--=============================================================

local B = getbase()
print(string.format("BASE = 0x%X", B))

-- 1. Does memory_read even work on this build?
local ok, v = pcall(memory_read, "int", B)
print("read base [int]:", ok, v)

-- 2. Read the PE header so we know BASE is really the module
--    base and not something offset. "MZ" = 0x5A4D at +0.
local mz = select(2, pcall(memory_read, "int", B))
print(string.format("MZ magic (expect 0x5A4D): 0x%X", mz or 0))

-- 3. PE optional header -> SizeOfImage tells us how big the
--    module actually is. Scanning past it is wasted time.
local e_lfanew = select(2, pcall(memory_read, "int", B + 0x3C))
print(string.format("e_lfanew = 0x%X", e_lfanew or 0))
if e_lfanew and e_lfanew > 0 and e_lfanew < 0x1000 then
    local sizeOfImage = select(2, pcall(memory_read, "int", B + e_lfanew + 0x50))
    print(string.format("SizeOfImage = 0x%X (%d bytes)", sizeOfImage or 0, sizeOfImage or 0))
end

-- 4. Heap scan sanity: does memory_read return floats from a
--    region we *know* should be readable (module .rdata)?
local rdata_probe = select(2, pcall(memory_read, "float", B + 0x500000))
print("rdata probe float:", rdata_probe)

-- 5. Wide scan across the whole module (not just 1MB..4MB).
--    Hybrid's ballistics is often in .data or a heap allocation
--    reached via a pointer in .data, so we may need to follow
--    a pointer rather than scan the raw module.
local found = 0
local t0 = tick()
for addr = B, B + 0x2000000, 0x4 do
    local ok2, pen = pcall(memory_read, "float", addr)
    if ok2 and pen and pen > 0.1 and pen < 10000 then
        local s_ok, spread = pcall(memory_read, "float", addr + 4)
        local r_ok, recoil = pcall(memory_read, "float", addr + 8)
        if s_ok and r_ok
           and spread >= 0 and spread < 0.5
           and recoil >= 0 and recoil < 5 then
            print(string.format("cand 0x%X  pen=%.3f spread=%.3f recoil=%.3f",
                addr, pen, spread, recoil))
            found = found + 1
            if found >= 20 then break end
        end
    end
end
print(string.format("wide scan: %d candidates in %.2fs", found, tick() - t0))

-- 6. Pointer-follow test: scan .data for pointers into heap,
--    deref each, and check the target for the float triple.
--    This catches structs allocated off-module.
print("--- pointer-follow scan ---")
local ptrFound = 0
for addr = B, B + 0x2000000, 0x8 do
    local p_ok, ptr = pcall(memory_read, "uintptr_t", addr)
    if p_ok and ptr and ptr > 0x10000 and ptr < 0x7FFFFFFFFFFF then
        local pen = select(2, pcall(memory_read, "float", ptr))
        if pen and pen > 0.1 and pen < 10000 then
            local spread = select(2, pcall(memory_read, "float", ptr + 4))
            local recoil = select(2, pcall(memory_read, "float", ptr + 8))
            if spread and recoil
               and spread >= 0 and spread < 0.5
               and recoil >= 0 and recoil < 5 then
                print(string.format("PTR 0x%X -> 0x%X  pen=%.3f spread=%.3f recoil=%.3f",
                    addr, ptr, pen, spread, recoil))
                ptrFound = ptrFound + 1
                if ptrFound >= 10 then break end
            end
        end
    end
end
print(string.format("pointer-follow: %d candidates", ptrFound))
