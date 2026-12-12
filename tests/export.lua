-- ==========================================================
--  Tests de l'export vers MCDU Web (lua/lib/export.lua), sans Conky
--  Usage :  lua tests/export.lua      (affiche OK ou la première erreur)
-- ==========================================================
local REPO = (debug.getinfo(1, "S").source:match("^@(.*)/tests/[^/]*$")) or "."
package.path = REPO .. "/lua/?.lua;" .. package.path
local E = require 'lib.export'

local n = 0
local function egal(a, b, msg)
    n = n + 1
    if a ~= b then error(string.format("%s : attendu %s, obtenu %s", msg, tostring(b), tostring(a)), 2) end
end

-- 1. JSON : objets triés, listes vides, nombres propres, chaînes échappées
egal(E.json({ b = 1, a = 0.25 }), '{"a":0.25,"b":1}', "objet trié")
egal(E.json({ __liste = true }), "[]", "liste vide")
egal(E.json({ { nom = "/", utilise = 5, total = 10 } }), '[{"nom":"/","total":10,"utilise":5}]', "liste d'objets")
egal(E.json(0.1234), "0.123", "arrondi")
egal(E.json(3.0), "3", "entier flottant")
egal(E.json(0 / 0), "0", "NaN remplacé")
egal(E.json('a"b\\c\n'), '"a\\"b\\\\c\\u000a"', "échappement")

-- 2. Fausse machine (mêmes formes que lib.sysinfo)
local machine = {
    uptime = 1234.5, cpu = { total = 0.2, cores = { 0.1, 0.3, 0.2, 0.2 } }, load = "0.42",
    mem = { total = 16e9, used = 4e9 },
    temps = { { label = "CPU", value = 48 }, { label = "nvme-0", value = 40 }, { label = "CPU", value = 47 } },
    disks = { { target = "/", used = 50, size = 100 }, { target = "/media/Mon disque", used = 1, size = 2 } },
    updates = 3, battery = { frac = 0.804, status = "Discharging" }, fan = 2400,
}
local S = {
    uptime = function() return machine.uptime end,
    cpu = function() return machine.cpu end,
    loadavg = function() return machine.load end,
    mem = function() return machine.mem end,
    temps = function() return machine.temps end,
    disks = function() return machine.disks end,
    updates = function() return machine.updates end,
    battery = function() return machine.battery end,
    fan = function() return machine.fan end,
}
local TOUT = { "uptime", "cpu", "cores", "load", "mem_total", "mem_used", "temp", "fans", "disques", "updates", "batterie" }
local m = E.mesures(S, 0, TOUT)
egal(m.uptime, 1234, "uptime entier")
egal(m.cores, 4, "cœurs")
egal(m.load, 0.42, "charge")
egal(m.temp[1].nom, "CPU", "capteur")
egal(m.temp[2].nom, "NVME0", "nom de capteur nettoyé")
egal(m.temp[3].nom, "CPU2", "nom de capteur unique")
egal(#m.disques, 1, "point de montage avec espace écarté")
egal(m.batterie.niveau, 80, "batterie")
egal(m.batterie.etat, "decharge", "état batterie")
egal(m.fans[1].valeur, 2400, "ventilateur")
-- Seules les mesures permises partent (MCDU refuserait tout le message sinon)
local p = E.mesures(S, 0, { "cpu", "uptime" })
local cles = 0
for _ in pairs(p) do cles = cles + 1 end
egal(cles, 2, "mesures limitées à celles permises")

-- 3. « A bougé » : seuils
local function copie(t) local c = {} for k, v in pairs(t) do c[k] = v end return c end
egal(E.a_bouge(nil, m), true, "premier message")
egal(E.a_bouge(m, copie(m)), false, "rien n'a bougé")
local c = copie(m); c.cpu = m.cpu + 0.05
egal(E.a_bouge(m, c), false, "CPU +5 points : pas assez")
c.cpu = m.cpu + 0.15
egal(E.a_bouge(m, c), true, "CPU +15 points")
c = copie(m); c.batterie = { niveau = 80, etat = "charge" }
egal(E.a_bouge(m, c), true, "branchement du chargeur")
c = copie(m); c.temp = { { nom = "CPU", valeur = 52 }, m.temp[2], m.temp[3] }
egal(E.a_bouge(m, c), true, "température +4 °C")
c = copie(m); c.fans = { { nom = "FAN", valeur = 2550 } }
egal(E.a_bouge(m, c), false, "ventilateur +150 tr/min : pas assez")
c.fans = { { nom = "FAN", valeur = 0 } }
egal(E.a_bouge(m, c), true, "ventilateur qui s'arrête")
c = copie(m); c.disques = { __liste = true }
egal(E.a_bouge(m, c), true, "disque disparu")

-- 4. Rythme : au plus toutes les 6 s, au moins toutes les 60 s
local envois = {}
E.lancer = function(_, corps) envois[#envois + 1] = corps; return true end
local P = { export = { envoyeur = "/x/envoi.py", mesures = TOUT } }
E.tick({}, S, 0)
egal(#envois, 0, "pas d'export sans profil")
E.tick(P, S, 100); egal(#envois, 1, "premier envoi")
E.tick(P, S, 103); egal(#envois, 1, "rien de neuf à 3 s")
machine.cpu = { total = 0.9, cores = machine.cpu.cores }
E.tick(P, S, 104); egal(#envois, 1, "changement, mais moins de 6 s")
E.tick(P, S, 107); egal(#envois, 2, "changement, après 6 s")
E.tick(P, S, 150); egal(#envois, 2, "stable : pas d'envoi")
E.tick(P, S, 167.5); egal(#envois, 3, "signe de vie après 60 s")
egal(envois[2]:find('"cpu":0.9', 1, true) ~= nil, true, "message complet avec la nouvelle valeur")

print("OK (" .. n .. " vérifications)")
