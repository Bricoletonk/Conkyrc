-- ==========================================================
--  Export des mesures vers MCDU Web
--
--  But : envoyer à MCDU Web les valeurs que le panneau vient de mesurer,
--        sans rien mesurer une deuxième fois.
--        - message COMPLET à chaque fois (jamais de « différences » :
--          un message perdu ne peut pas laisser une valeur périmée) ;
--        - envoyé dès qu'une valeur bouge vraiment (seuils ci-dessous),
--          6 s au plus souvent, et au moins une fois par minute (signe de vie).
--  L'envoi signé est fait par l'envoyeur Python de mcdu-web
--  (mcdu_conky_envoi.py), lancé en tâche de fond : l'affichage ne se fige jamais.
--  Le Lua de Conky ne sait ni signer (HMAC) ni chiffrer (TLS) : d'où ce partage.
--
--  Activé par le profil :
--      export = { envoyeur = "~/.local/lib/mcdu-agent/mcdu_conky_envoi.py",
--                 mesures = { "uptime", "cpu", ... } }   -- celles permises par MCDU
--  Rien n'est envoyé si « export » est absent (par défaut).
-- ==========================================================
local U = require 'lib.util'
local A = require 'lib.async'

local E = { dernier = nil, dernier_t = -1e9 }

E.PAS_MIN = 6        -- secondes entre deux envois, au moins (le récepteur en exige 5)
E.SIGNE_DE_VIE = 60  -- secondes : un envoi au moins par minute, même si rien ne bouge

-- Seuils au-delà desquels une valeur « a vraiment bougé »
E.SEUILS = {
    cpu = 0.10,          -- 10 points de CPU
    mem = 0.05,          -- 5 % de la mémoire totale
    load = 0.5,
    temp = 3,            -- °C
    disque = 0.01,       -- 1 % d'un disque
    batterie = 5,        -- points de batterie
    ventilateur = 300,   -- tr/min (et toujours quand il démarre ou s'arrête)
}

-- ---------------------------------------------------------------- JSON minimal
-- Nombres, chaînes, tableaux et objets seulement : c'est tout ce qu'on envoie.

local function chaine(s)
    return '"' .. s:gsub('[%c"\\]', function(c)
        if c == '"' then return '\\"' elseif c == "\\" then return "\\\\" end
        return string.format("\\u%04x", c:byte())
    end) .. '"'
end

local function json(v)
    local t = type(v)
    if t == "number" then
        if v ~= v or v == math.huge or v == -math.huge then return "0" end
        if math.type and math.type(v) == "integer" then return tostring(v) end
        if v == math.floor(v) and math.abs(v) < 2 ^ 53 then return string.format("%d", v) end
        local s = string.format("%.3f", v):gsub("0+$", ""):gsub("%.$", "")
        return s
    elseif t == "string" then return chaine(v)
    elseif t == "boolean" then return tostring(v)
    elseif t == "table" then
        if v.__liste or v[1] ~= nil then
            local p = {}
            for _, x in ipairs(v) do p[#p + 1] = json(x) end
            return "[" .. table.concat(p, ",") .. "]"
        end
        local cles = {}
        for k in pairs(v) do if k ~= "__liste" then cles[#cles + 1] = k end end
        table.sort(cles)
        local p = {}
        for _, k in ipairs(cles) do p[#p + 1] = chaine(k) .. ":" .. json(v[k]) end
        return "{" .. table.concat(p, ",") .. "}"
    end
    return "null"
end
E.json = json

-- ---------------------------------------------------------------- Noms acceptés par MCDU
-- MCDU n'accepte que des identifiants à forme fixe (aucun texte libre) :
-- capteurs en majuscules et chiffres (12 au plus), points de montage simples.

local function nom_capteur(label, vus)
    local n = U.upper(label or ""):gsub("[^A-Z0-9]", ""):sub(1, 12)
    if n == "" then n = "T" end
    local base, i = n, 2
    while vus[n] do n = base:sub(1, 12 - #tostring(i)) .. i; i = i + 1 end
    vus[n] = true
    return n
end

local function point_montage_valide(p)
    return type(p) == "string" and #p <= 64 and p:match("^/[A-Za-z0-9._/-]*$") ~= nil
end

-- « Not charging » : sur secteur, charge arrêtée à son seuil (ThinkPad) : comptée comme pleine.
local ETATS_BATTERIE = { Charging = "charge", Discharging = "decharge", Full = "pleine", ["Not charging"] = "pleine" }

-- ---------------------------------------------------------------- Mesures

-- Construit le message à partir des fonctions du panneau (S = lib.sysinfo).
-- `permises` : liste des mesures que MCDU accepte pour cette machine.
function E.mesures(S, now, permises)
    local veut = {}
    for _, k in ipairs(permises or {}) do veut[k] = true end
    local m = {}
    if veut.uptime then
        local u = S.uptime()
        if u then m.uptime = math.floor(u) end
    end
    if veut.cpu or veut.cores then
        local c = S.cpu()
        if veut.cpu and c and c.total then m.cpu = math.floor(c.total * 1000 + 0.5) / 1000 end
        if veut.cores and c and #c.cores > 0 then m.cores = #c.cores end
    end
    if veut.load then
        local l = S.loadavg()
        if l and tonumber(l) then m.load = math.floor(tonumber(l) * 100 + 0.5) / 100 end
    end
    if veut.mem_total or veut.mem_used then
        local mem = S.mem()
        if mem then
            if veut.mem_total then m.mem_total = math.floor(mem.total) end
            if veut.mem_used then m.mem_used = math.floor(mem.used) end
        end
    end
    if veut.temp then
        local t, vus = { __liste = true }, {}
        for _, s in ipairs(S.temps(now) or {}) do
            if #t < 16 and s.value then t[#t + 1] = { nom = nom_capteur(s.label, vus), valeur = s.value } end
        end
        m.temp = t
    end
    if veut.disques then
        local d = { __liste = true }
        for _, x in ipairs(S.disks(now) or {}) do
            if #d < 16 and point_montage_valide(x.target) then
                d[#d + 1] = { nom = x.target, utilise = math.floor(x.used), total = math.floor(x.size) }
            end
        end
        m.disques = d
    end
    if veut.fans then
        -- Le ventilateur principal, tel que le panneau le lit (tr/min) ; absent sur une
        -- machine sans ventilateur lisible (Pi sans boîtier ventilé, par exemple).
        local rpm = S.fan(now)
        if rpm and rpm >= 0 then m.fans = { { nom = "FAN", valeur = math.floor(rpm + 0.5) } } end
    end
    if veut.updates then
        local n = S.updates(now)
        if n then m.updates = n end
    end
    if veut.batterie then
        local b = S.battery()
        if b and b.frac then
            m.batterie = { niveau = math.floor(b.frac * 100 + 0.5), etat = ETATS_BATTERIE[b.status] or "inconnu" }
        end
    end
    return m
end

-- ---------------------------------------------------------------- Faut-il envoyer ?

local function ecart(a, b) return math.abs((a or 0) - (b or 0)) end

local function par_nom(liste)
    local t = {}
    for _, x in ipairs(liste or {}) do t[x.nom] = x end
    return t
end

-- Vrai si `n` diffère vraiment de `a` (le dernier message envoyé).
function E.a_bouge(a, n)
    if not a then return true end
    local S = E.SEUILS
    if ecart(a.cpu, n.cpu) >= S.cpu or ecart(a.load, n.load) >= S.load then return true end
    if (a.cores or 0) ~= (n.cores or 0) or (a.updates or -1) ~= (n.updates or -1) then return true end
    if n.mem_total and n.mem_total > 0 and ecart(a.mem_used, n.mem_used) / n.mem_total >= S.mem then return true end
    -- Températures : un capteur qui apparaît, disparaît ou bouge de 3 °C
    local ta, tn = par_nom(a.temp), par_nom(n.temp)
    for k, x in pairs(tn) do if not ta[k] or ecart(ta[k].valeur, x.valeur) >= S.temp then return true end end
    for k in pairs(ta) do if not tn[k] then return true end end
    -- Disques : un disque qui apparaît, disparaît ou bouge de 1 %
    local da, dn = par_nom(a.disques), par_nom(n.disques)
    for k, x in pairs(dn) do
        if not da[k] or (x.total > 0 and ecart(da[k].utilise, x.utilise) / x.total >= S.disque) then return true end
    end
    for k in pairs(da) do if not dn[k] then return true end end
    -- Ventilateur : il démarre, s'arrête, ou change de 300 tr/min
    local fa, fn = (a.fans or {})[1], (n.fans or {})[1]
    if (fa == nil) ~= (fn == nil) then return true end
    if fn and ((fa.valeur > 0) ~= (fn.valeur > 0) or ecart(fa.valeur, fn.valeur) >= S.ventilateur) then return true end
    -- Batterie : état qui change, ou 5 points
    local ba, bn = a.batterie, n.batterie
    if (ba == nil) ~= (bn == nil) then return true end
    if bn and (ba.etat ~= bn.etat or ecart(ba.niveau, bn.niveau) >= S.batterie) then return true end
    return false
end

-- ---------------------------------------------------------------- Envoi

local function q(s) return "'" .. s:gsub("'", "'\\''") .. "'" end

local function chemin(p)
    if p:sub(1, 2) == "~/" then return (os.getenv("HOME") or "") .. p:sub(2) end
    return p
end

-- Lance l'envoyeur en tâche de fond, les mesures sur son entrée standard.
-- (Remplaçable dans les tests.)
function E.lancer(envoyeur, corps)
    if not A.dir then A.init() end
    local f = io.open(A.dir .. "/export.json", "w")
    if not f then return false end
    f:write(corps)
    f:close()
    os.execute(string.format("(timeout 15 python3 %s < %s) >/dev/null 2>&1 &",
        q(chemin(envoyeur)), q(A.dir .. "/export.json")))
    return true
end

-- Appelé à chaque image ; ne fait quelque chose qu'une fois par seconde au plus.
function E.tick(P, S, now)
    local cfg = P and P.export
    if type(cfg) ~= "table" or not cfg.envoyeur then return end
    if E.verifie_t and now - E.verifie_t < 1 then return end
    E.verifie_t = now
    local ecoule = now - E.dernier_t
    if ecoule < E.PAS_MIN then return end
    local m = E.mesures(S, now, cfg.mesures)
    if next(m) == nil then return end
    if ecoule >= E.SIGNE_DE_VIE or E.a_bouge(E.dernier, m) then
        if E.lancer(cfg.envoyeur, json(m)) then
            E.dernier, E.dernier_t = m, now
        end
    end
end

return E
