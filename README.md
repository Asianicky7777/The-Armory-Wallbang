# The Armory :: Hybrid Wallbang (Matcha)

Wallbang + wall-aware aim assist for The Armory (Hybrid build) on the
Matcha executor.

## Requirements
- Matcha executor
- **Unsafe LuaU Execution ENABLED** (for the memory path)
- The Armory (Hybrid build)

## Files
- `main.lua` — the script
- `diagnostics.lua` — standalone scanner; run this first if `main.lua`
  reports "Ballistics @ 0x..." never appears in console
- `config.cfg` — auto-created; stores your slider values between runs

## Usage
1. Enable Unsafe LuaU in Matcha settings.
2. Execute `main.lua`.
3. Toggle "Enable Wallbang" — you should see a `Ballistics @ 0x...`
   notification within ~2 seconds.
4. Adjust "Penetration (studs)".

## Paths (how it works)
| Path | What it does | Needs Unsafe LuaU |
|------|--------------|-------------------|
| **Memory** | Signature-scans for the Hybrid ballistics struct (pen, spread, recoil, weapon-id) via pointer-follow, then writes `pen_studs`. Self-heals on build changes. | Yes |
| **GC fallback** | Clears `FilterDescendantsInstances` on `RaycastParams` tables found in GC. | No |
| **Aim assist** | `WorldToScreen` FOV targeting with optional visibility check. | No |

If you never see the `Ballistics @ 0x...` notification, you're on GC-only —
which requires the muzzle to be at/near the wall. That's expected on builds
where Hybrid keeps ballistics server-side.

## Troubleshooting
| Symptom | Cause | Fix |
|---------|-------|-----|
| No UI tab | Script errored before `UI.AddTab` | Check Matcha console |
| `candidates: 0` in diagnostics | Ballistics not client-side | GC-only; wall-hug required |
| Memory disabled after 20 fails | Offsets moved + rescan failed | Click "Rescan Offset" |
| Crash on enable | Unsafe LuaU off, or stale write | Re-enable Unsafe LuaU; run `diagnostics.lua` |

## Disclaimer
For educational use in your own private sessions. Using this in public
servers may violate Roblox TOS and The Armory's rules. You are responsible
for your account.
