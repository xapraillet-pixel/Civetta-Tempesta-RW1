-- RW1 v65 : plus de liens invisibles (Raceware). L'aileron tient a la fois au cote gauche, au cote droit, a la boite et a la structure arriere :
-- quand un seul de ces appuis cassait, il restait pendu aux autres sans rien de visible entre les deux. Ici, un appui essentiel perdu lache le reste un instant plus tard.
-- Rien ici ne casse une voiture entiere : on attend que le jeu ait casse un groupe. Branche dans rw1_dse.jbeam par Outils/souplesse_jbeam.py.
local M = {}
M.type = "auxiliary"
M.defaultOrder = 1031

local WING = {"rw1_ail_L", "rw1_ail_R"}
-- need : tous ces groupes casses ; drop : ce qui lache ; delay en s
local RULES = {
  {need = {"rw1_ail_L"}, drop = WING, delay = 0.35},
  {need = {"rw1_ail_R"}, drop = WING, delay = 0.35},
  {need = {"rw1_crashbox_R"}, drop = WING, delay = 0.15},
  {need = {"rw1_cap_L", "rw1_cap_R", "rw1_cap_L_C", "rw1_cap_R_C"}, drop = WING, delay = 0.25},
  {need = {"rw1_oilcooler_mount"}, drop = {"rw1_oilcooler_hoses"}, delay = 0.5}
}
-- v67 : un bras tient a la caisse et a la roue. Roue arrachee, il s'etirait en ruban : au-dela de GAP metres de trop, il disparait. {groupe, noeud, noeud}
local GAP = 0.30
local HIDE = { --- MASQUES : ecrits par pieces_cassables.py
  {"rw1_hide_brk_hose_R", "rl_uwf", "rl_ubj"},
  {"rw1_hide_brk_hose_R_R", "rr_ubj", "rr_uwf"},
  {"rw1_hide_hyb_halfshafts", "hym2", "fl_upx"},
  {"rw1_hide_hyb_halfshafts_R", "hym1", "fr_upx"},
  {"rw1_hide_sens_wire_R", "rl_ubj", "gb_d2l"},
  {"rw1_hide_sens_wire_R_R", "rr_ubj", "gb_d2r"},
  {"rw1_hide_sk_halfshafts", "rl_pl", "rdiff"},
  {"rw1_hide_sk_halfshafts", "rl_ubj", "rdiff"},
  {"rw1_hide_sk_halfshafts", "rl_ubj", "rl_pl"},
  {"rw1_hide_sk_halfshafts_R", "rr_pl", "rdiff"},
  {"rw1_hide_sk_halfshafts_R", "rr_ubj", "rdiff"},
  {"rw1_hide_sk_halfshafts_R", "rr_ubj", "rr_pl"},
  {"rw1_hide_sk_halfshaft_boots", "rl_pl", "rl_toei"},
  {"rw1_hide_sk_halfshaft_boots", "rl_ubj", "rl_toei"},
  {"rw1_hide_sk_halfshaft_boots", "rl_ubj", "rl_pl"},
  {"rw1_hide_sk_halfshaft_boots_R", "rr_pl", "rr_toei"},
  {"rw1_hide_sk_halfshaft_boots_R", "rr_ubj", "rr_toei"},
  {"rw1_hide_sk_halfshaft_boots_R", "rr_ubj", "rr_pl"},
  {"rw1_hide_susp_arb_F", "arbf1r", "arbf1l"},
  {"rw1_hide_susp_arb_F", "arbf3l", "arbf1l"},
  {"rw1_hide_susp_arb_F", "arbf3l", "arbf1r"},
  {"rw1_hide_susp_arb_F", "fl_fa1", "arbf1l"},
  {"rw1_hide_susp_arb_F", "fl_fa1", "arbf1r"},
  {"rw1_hide_susp_arb_F", "fl_fa1", "arbf3l"},
  {"rw1_hide_susp_arb_F", "fr_fa1", "arbf1l"},
  {"rw1_hide_susp_arb_F", "fr_fa1", "arbf1r"},
  {"rw1_hide_susp_arb_F", "fr_fa1", "arbf3l"},
  {"rw1_hide_susp_arb_F", "fr_fa1", "fl_fa1"},
  {"rw1_hide_susp_arb_F_L", "arbf3l", "arbf1l"},
  {"rw1_hide_susp_arb_F_L", "fl_fa1", "arbf1l"},
  {"rw1_hide_susp_arb_F_L", "fl_fa1", "arbf3l"},
  {"rw1_hide_susp_arb_F_L", "fl_pl", "arbf1l"},
  {"rw1_hide_susp_arb_F_L", "fl_pl", "arbf3l"},
  {"rw1_hide_susp_arb_F_L", "fl_pl", "fl_fa1"},
  {"rw1_hide_susp_arb_F_R", "arbf3r", "arbf1r"},
  {"rw1_hide_susp_arb_F_R", "fr_fa1", "arbf1r"},
  {"rw1_hide_susp_arb_F_R", "fr_fa1", "arbf3r"},
  {"rw1_hide_susp_arb_F_R", "fr_pl", "arbf1r"},
  {"rw1_hide_susp_arb_F_R", "fr_pl", "arbf3r"},
  {"rw1_hide_susp_arb_F_R", "fr_pl", "fr_fa1"},
  {"rw1_hide_susp_boot_FL", "fl_bto", "fl_bti"},
  {"rw1_hide_susp_boot_FL", "fl_uwf", "fl_bti"},
  {"rw1_hide_susp_boot_FL", "fl_uwf", "fl_bto"},
  {"rw1_hide_susp_boot_FR", "fr_bto", "fr_bti"},
  {"rw1_hide_susp_boot_FR", "fr_uwf", "fr_bti"},
  {"rw1_hide_susp_boot_FR", "fr_uwf", "fr_bto"},
  {"rw1_hide_susp_damper_FL", "fl_dmb", "fl_dft"},
  {"rw1_hide_susp_damper_FL", "fr_uwf", "fl_dft"},
  {"rw1_hide_susp_damper_FL", "fr_uwf", "fl_dmb"},
  {"rw1_hide_susp_damper_FR", "fr_dft", "fl_uwf"},
  {"rw1_hide_susp_damper_FR", "fr_dmb", "fl_uwf"},
  {"rw1_hide_susp_damper_FR", "fr_dmb", "fr_dft"},
  {"rw1_hide_susp_damprod_FL", "fl_rkd", "fl_dft"},
  {"rw1_hide_susp_damprod_FL", "fr_uwf", "fl_dft"},
  {"rw1_hide_susp_damprod_FL", "fr_uwf", "fl_rkd"},
  {"rw1_hide_susp_damprod_FR", "fr_dft", "fl_uwf"},
  {"rw1_hide_susp_damprod_FR", "fr_rkd", "fl_uwf"},
  {"rw1_hide_susp_damprod_FR", "fr_rkd", "fr_dft"},
  {"rw1_hide_susp_lowerarm_F", "fl_lwr", "fl_lbj"},
  {"rw1_hide_susp_lowerarm_F_R", "fr_lbj", "fr_lwr"},
  {"rw1_hide_susp_pushrod_FL", "fl_pl", "fl_lwr"},
  {"rw1_hide_susp_pushrod_FL", "fl_rkp", "fl_lwr"},
  {"rw1_hide_susp_pushrod_FL", "fl_rkp", "fl_pl"},
  {"rw1_hide_susp_pushrod_FR", "fr_pl", "fr_lwr"},
  {"rw1_hide_susp_pushrod_FR", "fr_rkp", "fr_lwr"},
  {"rw1_hide_susp_pushrod_FR", "fr_rkp", "fr_pl"},
  {"rw1_hide_susp_rocker_FL", "fl_rkp", "fl_rkd"},
  {"rw1_hide_susp_rocker_FL", "fl_t0", "fl_rkd"},
  {"rw1_hide_susp_rocker_FL", "fl_t0", "fl_rkp"},
  {"rw1_hide_susp_rocker_FR", "fr_rkp", "fr_rkd"},
  {"rw1_hide_susp_rocker_FR", "fr_t0", "fr_rkd"},
  {"rw1_hide_susp_rocker_FR", "fr_t0", "fr_rkp"},
  {"rw1_hide_susp_spring_FL", "fl_rkd", "fl_dmb"},
  {"rw1_hide_susp_spring_FL", "fr_uwf", "fl_dmb"},
  {"rw1_hide_susp_spring_FL", "fr_uwf", "fl_rkd"},
  {"rw1_hide_susp_spring_FR", "fr_dmb", "fl_uwf"},
  {"rw1_hide_susp_spring_FR", "fr_rkd", "fl_uwf"},
  {"rw1_hide_susp_spring_FR", "fr_rkd", "fr_dmb"},
  {"rw1_hide_susp_tierod_FL", "fl_str", "fl_rack"},
  {"rw1_hide_susp_tierod_FL", "fl_t0", "fl_rack"},
  {"rw1_hide_susp_tierod_FL", "fl_t0", "fl_str"},
  {"rw1_hide_susp_tierod_FR", "fr_str", "fr_rack"},
  {"rw1_hide_susp_tierod_FR", "fr_t0", "fr_rack"},
  {"rw1_hide_susp_tierod_FR", "fr_t0", "fr_str"},
  {"rw1_hide_susp_upperarm_F", "fl_uwf", "fl_ubj"},
  {"rw1_hide_susp_upperarm_F_R", "fr_uwf", "fr_ubj"},
  {"rw1_hide_susp_arb_R", "arbr1r", "arbr1l"},
  {"rw1_hide_susp_arb_R", "arbr2l", "arbr1l"},
  {"rw1_hide_susp_arb_R", "arbr2l", "arbr1r"},
  {"rw1_hide_susp_arb_R", "arbr2r", "arbr1l"},
  {"rw1_hide_susp_arb_R", "arbr2r", "arbr1r"},
  {"rw1_hide_susp_arb_R", "arbr2r", "arbr2l"},
  {"rw1_hide_susp_arb_R", "arbr3l", "arbr1l"},
  {"rw1_hide_susp_arb_R", "arbr3l", "arbr1r"},
  {"rw1_hide_susp_arb_R", "arbr3l", "arbr2l"},
  {"rw1_hide_susp_arb_R", "arbr3l", "arbr2r"},
  {"rw1_hide_susp_arb_R_L", "arbr2l", "arbr1l"},
  {"rw1_hide_susp_arb_R_L", "arbr3l", "arbr1l"},
  {"rw1_hide_susp_arb_R_L", "arbr3l", "arbr2l"},
  {"rw1_hide_susp_arb_R_R", "arbr2r", "arbr1r"},
  {"rw1_hide_susp_arb_R_R", "arbr3r", "arbr1r"},
  {"rw1_hide_susp_arb_R_R", "arbr3r", "arbr2r"},
  {"rw1_hide_susp_lowerarm_R", "rl_lwf", "rl_lbj"},
  {"rw1_hide_susp_lowerarm_R_R", "rr_lbj", "rr_lwf"},
  {"rw1_hide_susp_pushrod_R", "rl_t0", "rl_lbj"},
  {"rw1_hide_susp_pushrod_R", "rl_pl", "rl_lbj"},
  {"rw1_hide_susp_pushrod_R", "rl_pl", "rl_t0"},
  {"rw1_hide_susp_pushrod_R_R", "rr_lbj", "rr_t0"},
  {"rw1_hide_susp_pushrod_R_R", "rr_pl", "rr_t0"},
  {"rw1_hide_susp_pushrod_R_R", "rr_pl", "rr_lbj"},
  {"rw1_hide_susp_tierod_R", "rl_toei", "rl_toeo"},
  {"rw1_hide_susp_tierod_R_R", "rr_toeo", "rr_toei"},
  {"rw1_hide_susp_upperarm_R", "rl_uwf", "rl_ubj"},
  {"rw1_hide_susp_upperarm_R_R", "rr_ubj", "rr_uwf"},
}
local pairsToWatch, hidden = {}, {}
local first = {}                  -- une poutre temoin par groupe
local wait, done = {}, {}
local timer = 0

local function gone(names)
  for _, g in ipairs(names) do
    if not first[g] or not obj:beamIsBroken(first[g]) then return false end
  end
  return true
end

local function updateGFX(dt)
  timer = timer + dt
  if timer < 0.05 then return end
  for _, p in ipairs(pairsToWatch) do
    if not hidden[p[1]] and obj:nodeLength(p[2], p[3]) > p[4] then
      hidden[p[1]] = true
      beamstate.triggerDeformGroup(p[1])
    end
  end
  for i, r in ipairs(RULES) do
    if not done[i] and gone(r.need) then
      wait[i] = (wait[i] or 0) + timer
      if wait[i] >= r.delay then
        done[i] = true
        for _, g in ipairs(r.drop) do
          if first[g] and not obj:beamIsBroken(first[g]) then beamstate.breakBreakGroup(g) end
        end
      end
    end
  end
  timer = 0
end

local function reset() wait, done, hidden, timer = {}, {}, {}, 0 end

local function init()
  first = {}
  for _, b in pairs(v.data.beams or {}) do
    if type(b.breakGroup) == "string" and (b.breakGroupType or 0) == 0 and not first[b.breakGroup] then first[b.breakGroup] = b.cid end
  end
  local id = {}
  pairsToWatch = {}
  for _, n in pairs(v.data.nodes or {}) do if n.name then id[n.name] = n end end
  for _, h in ipairs(HIDE) do
    local a, b = id[h[2]], id[h[3]]
    if a and b then
      local dx, dy, dz = a.pos.x - b.pos.x, a.pos.y - b.pos.y, a.pos.z - b.pos.z
      pairsToWatch[#pairsToWatch + 1] = {h[1], a.cid, b.cid, math.sqrt(dx * dx + dy * dy + dz * dz) + GAP}
    end
  end
  reset()
end

M.init = init
M.reset = reset
M.updateGFX = updateGFX
return M
