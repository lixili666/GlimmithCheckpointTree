-- Checkpoint Tree for The Artisan of Glimmith
-- UE4SS 4.0.0 Lua mod + native board snapshot bridge (Scripts/cp_native.dll).
-- Each puzzle has its own persisted tree of board checkpoints (colours, borders, regions).
-- Notes/drawings and the game's undo history are intentionally NOT part of a checkpoint.
local TAG = "[CPT] "
local function log(fmt, ...)
    local ok, msg = pcall(string.format, fmt, ...)
    if not ok then msg = tostring(fmt) .. " (log format error: " .. tostring(msg) .. ")" end
    pcall(function() print(TAG .. msg .. "\n") end)
end
local function valid(o)
    return o ~= nil and o.IsValid ~= nil and o:IsValid()
end

-- ---------------------------------------------------------------------------------------
-- paths / native bridge
-- ---------------------------------------------------------------------------------------
local src = debug.getinfo(1, "S").source or ""
local scriptPath = src:gsub("^@", "")
local scriptDir = scriptPath:match("^(.*)[\\/][^\\/]+$") or "."
local modDir = scriptDir:match("^(.*)[\\/]Scripts$") or scriptDir
local bridgeDir = modDir .. "\\bridge"
pcall(function() os.execute('mkdir "' .. bridgeDir .. '" >nul 2>nul') end)

local cp = package.loadlib(scriptDir .. "\\cp_native.dll", "cp_run")
local function native(cmd)
    if not cp then return nil end
    local f = io.open(bridgeDir .. "\\cmd.txt", "wb")
    if not f then return nil end
    f:write(cmd)
    f:close()
    local ok = pcall(cp)
    if not ok then return nil end
    local rf = io.open(bridgeDir .. "\\resp.bin", "rb")
    if not rf then return nil end
    local data = rf:read("*a")
    rf:close()
    return data
end

local function nativeDepth(S)
    local r = native(string.format("depth %x", S.gridAddr))
    return tonumber(r and r:match("OK depth=(%-?%d+)"))
end

local function snapGrid(S)
    local r = native(string.format("snap %x", S.gridAddr))
    if r and r:sub(1, 4) == "CPS1" then return r end
    return nil
end

local function restoreSnapshot(S, snap)
    local f = io.open(bridgeDir .. "\\in.bin", "wb")
    if not f then return false, "write_in" end
    f:write(snap)
    f:close()
    local r = native(string.format("restore %x", S.gridAddr))
    if r and r:sub(1, 2) == "OK" then return true end
    return false, r or "no_response"
end

local function pollUndoRequests()
    local r = native("poll")
    return tonumber(r and r:match("undo_requests=(%d+)"))
end

local function updateNativeUndo(S)
    if not S then return end
    local top = -1
    if #S.undoStack > 0 then top = S.undoStack[#S.undoStack].depth or -1 end
    native(string.format("setundo %x %d", S.gridAddr, top))
end

-- ---------------------------------------------------------------------------------------
-- small utilities
-- ---------------------------------------------------------------------------------------
local function fnv1a(text)
    local h = 2166136261
    for i = 1, #text do h = ((h ~ text:byte(i)) * 16777619) & 0xffffffff end
    return ("%08X"):format(h)
end

local function tohex(s)
    return (s:gsub(".", function(c) return string.format("%02x", string.byte(c)) end))
end

local function fromhex(h)
    if not h or #h % 2 ~= 0 then return nil end
    local ok, result = pcall(function()
        return (h:gsub("..", function(cc) return string.char(tonumber(cc, 16)) end))
    end)
    return ok and result or nil
end

-- Snapshot header: magic(4) version(4) depth(4) counts(4*4) then board arrays.
-- Depth is metadata only; equality ignores it.
local function boardOnly(snap)
    if not snap or #snap < 28 then return nil end
    return snap:sub(1, 8) .. snap:sub(13)
end

local function countNodes(S)
    local n = 0
    for _ in pairs(S.nodes) do n = n + 1 end
    return n
end

-- ---------------------------------------------------------------------------------------
-- view state & tiny feedback helpers
-- ---------------------------------------------------------------------------------------
local V = {
    screenW = nil, screenH = nil, root = nil, rootSlot = nil, tree = nil,
    barRoot = nil, barSlot = nil, barX = 0, barY = 0, barW = 0, barH = 0,
    buttons = {}, toast = nil, toastBg = nil, toastSlot = nil, toastText = "", toastUntil = 0,
    panelRoot = nil, panelSlot = nil, panelHits = {}, panelH = 0,
    treeOpen = false, panelDirty = false, page = 1,
    nextPoll = 0,
    btnStyle = nil, btnFont = nil, difficultyWidget = nil, diffW = 269, diffH = 78,
}
local S = nil
local NATIVE_READY = false

local function setToast(text, role)
    V.toastText = text or ""
    V.toastUntil = text and (os.clock() + 4.2) or 0
    if V.toastBg and valid(V.toastBg) then
        pcall(function() V.toastBg:SetVisibility(text and 3 or 2) end)
    end
    if V.toast and valid(V.toast) then
        pcall(function()
            V.toast:SetText(FText(text or ""))
            if text then
                local col = role == "error" and { R = 0.58, G = 0.10, B = 0.08, A = 1 } or { R = 0.055, G = 0.045, B = 0.040, A = 1 }
                V.toast:SetColorAndOpacity({ SpecifiedColor = col, ColorUseRule = 0 })
            end
        end)
    end
end

local function markTreeChanged()
    V.panelDirty = true
end

-- ---------------------------------------------------------------------------------------
-- persistence (one file per campaign/save-slot + puzzle)
-- ---------------------------------------------------------------------------------------
-- Tree files live in the mod's own trees folder (an ASCII path). The Windows Lua io
-- library cannot open the Chinese-localized %LOCALAPPDATA% path of this user.
local savedDir = modDir .. "\\trees\\"
pcall(function() os.execute('mkdir "' .. modDir .. '\\trees" >nul 2>nul') end)
log("treesDir=%s", savedDir)

local function computeScope(cube)
    local ok, res = pcall(function()
        local man = FindFirstOf("PuzzleManager")
        if not valid(man) then return "unknown" end
        local active = man.ActiveSaveData
        if not valid(active) then return "active" end
        local scope = nil
        man.AllSaveData:ForEach(function(camp, val)
            local v = val:get()
            if v and v:IsValid() then
                v.SaveSlots:ForEach(function(i, save)
                    local s = save:get()
                    if s and s:IsValid() and s:GetAddress() == active:GetAddress() then
                        scope = tostring(camp:get()) .. "-" .. tostring(i:get())
                    end
                end)
            end
        end)
        return scope or "slot"
    end)
    return ok and res or "scope"
end

local function loadTree(T)
    local f = io.open(T.path, "rb")
    if not f then return end
    local text = f:read("*a") or ""
    f:close()
    local version = text:match("^CTREE (%d+)")
    if version ~= "1" then
        log("tree file %s has unsupported version", T.path)
        return
    end
    local filePuzzle = text:match("[\r\n]puzzle ([^\r\n]+)")
    if filePuzzle and filePuzzle ~= T.puzzleId then
        log("tree file puzzle mismatch: %s vs %s", tostring(filePuzzle), T.puzzleId)
        return
    end
    local nodes = {}
    local nextId = tonumber(text:match("[\r\n]next (%d+)")) or 1
    local active = tonumber(text:match("[\r\n]active (%d+)")) or 0
    for line in (text .. "\n"):gmatch("([^\r\n]+)") do
        local id, parent, created, hex = line:match("^(%d+) (%d+) (%d+) (%x+)$")
        if id then
            local snap = fromhex(hex)
            if snap and #snap >= 28 and snap:sub(1, 4) == "CPS1" then
                id = tonumber(id)
                nodes[id] = {
                    id = id, parent = tonumber(parent) or 0,
                    created = tonumber(created) or 0, snap = snap,
                }
                if id >= nextId then nextId = id + 1 end
            end
        end
    end
    for _, node in pairs(nodes) do
        if node.parent ~= 0 and not nodes[node.parent] then node.parent = 0 end
    end
    if not nodes[active] then active = 0 end
    T.nodes = nodes
    T.nextId = nextId
    T.active = active
    log("tree loaded: %s nodes=%d next=%d active=%d", T.path, countNodes(T), nextId, active)
end

local function persistTree(T)
    local f = io.open(T.path, "wb")
    if not f then
        log("cannot write tree file %s", T.path)
        return false
    end
    local lines = {
        "CTREE 1",
        "puzzle " .. T.puzzleId,
        "scope " .. T.scope,
        "next " .. T.nextId,
        "active " .. T.active,
    }
    local ids = {}
    for id in pairs(T.nodes) do ids[#ids + 1] = id end
    table.sort(ids)
    lines[#lines + 1] = "nodes " .. #ids
    for _, id in ipairs(ids) do
        local n = T.nodes[id]
        lines[#lines + 1] = string.format("%d %d %d %s", id, n.parent, n.created, tohex(n.snap))
    end
    local ok = pcall(function() f:write(table.concat(lines, "\n") .. "\n") end)
    f:close()
    return ok
end

-- ---------------------------------------------------------------------------------------
-- tree operations
-- ---------------------------------------------------------------------------------------
-- Rows are in displayed top-to-bottom order (depth-first pre-order); `number` is the
-- user-visible checkpoint number and is always 1..N with no gaps.
local function buildTreeRows(T)
    local rows = { { kind = "root", number = 0 } }
    local children = {}
    for id, node in pairs(T.nodes) do
        local p = node.parent
        if p ~= 0 and not T.nodes[p] then p = 0; node.parent = 0 end
        children[p] = children[p] or {}
        children[p][#children[p] + 1] = id
    end
    for _, list in pairs(children) do table.sort(list) end
    local number = 0
    local function walk(pid, prefix)
        local list = children[pid] or {}
        for i, id in ipairs(list) do
            local last = (i == #list)
            local connector = last and "└─ " or "├─ "
            number = number + 1
            rows[#rows + 1] = { kind = "node", id = id, prefix = prefix .. connector, number = number }
            walk(id, prefix .. (last and "   " or "│  "))
        end
    end
    walk(0, "")
    return rows, number
end

local function displayNumber(T, id)
    if id == 0 or not T.nodes[id] then return nil end
    local rows = buildTreeRows(T)
    for _, row in ipairs(rows) do
        if row.kind == "node" and row.id == id then return row.number end
    end
    return nil
end

local function collectSubtree(T, rootId)
    local ids = {}
    local function visit(id)
        local node = T.nodes[id]
        if not node then return end
        ids[#ids + 1] = id
        for cid, child in pairs(T.nodes) do
            if child.parent == id then visit(cid) end
        end
    end
    visit(rootId)
    table.sort(ids)
    return ids
end

local function saveCheckpoint(T)
    local snap = snapGrid(T)
    if not snap then return false, "snapshot" end
    local depth = nativeDepth(T)
    if not depth then return false, "depth" end
    local prevActive = T.active
    local id = T.nextId
    T.nextId = id + 1
    T.nodes[id] = { id = id, parent = (prevActive > 0 and T.nodes[prevActive]) and prevActive or 0,
                    created = os.time(), snap = snap }
    T.active = id
    T.undoStack[#T.undoStack + 1] = { kind = "save", nodeId = id, prevActive = prevActive, depth = depth }
    local wrote = persistTree(T)
    updateNativeUndo(T)
    markTreeChanged()
    local number = displayNumber(T, id) or id
    log("saved node#%d (display #%d) parent=%d depth=%d", id, number, T.nodes[id].parent, depth)
    return true, number, wrote
end

local function deleteNode(T, id)
    local node = T.nodes[id]
    if not node then return false, "missing" end
    local depth = nativeDepth(T)
    if not depth then return false, "depth" end
    -- Deleting a node deletes its whole subtree. The complete subtree is kept in the
    -- in-memory undo record so a single Undo restores the parent and every descendant.
    local ids = collectSubtree(T, id)
    local copies = {}
    for _, nid in ipairs(ids) do
        local n = T.nodes[nid]
        copies[#copies + 1] = { id = n.id, parent = n.parent, created = n.created, snap = n.snap }
    end
    local removed = {}
    for _, nid in ipairs(ids) do removed[nid] = true end
    local prevActive = T.active
    local number = displayNumber(T, id) or id
    local rootParent = node.parent
    T.undoStack[#T.undoStack + 1] = {
        kind = "delete",
        rootId = id, nodes = copies, labelNumber = number, prevActive = prevActive, depth = depth,
    }
    for _, nid in ipairs(ids) do T.nodes[nid] = nil end
    if removed[prevActive] then T.active = rootParent end
    local wrote = persistTree(T)
    updateNativeUndo(T)
    markTreeChanged()
    log("deleted node#%d (display #%d) and %d descendants; previousActive=%d depth=%d",
        id, number, #ids - 1, prevActive, depth)
    return true, number, #ids, wrote
end

local function restoreNode(T, id)
    local node = T.nodes[id]
    if not node then return false, "missing" end
    local cur = snapGrid(T)
    if not cur then return false, "snapshot" end
    if T.active == id and boardOnly(cur) == boardOnly(node.snap) then
        return true, id, true -- already exactly here
    end
    local prevActive = T.active
    local ok, err = restoreSnapshot(T, node.snap)
    if not ok then
        log("restore node#%d failed: %s", id, tostring(err))
        return false, "restore"
    end
    local depth = nativeDepth(T)
    if not depth then return false, "depth" end
    T.undoStack[#T.undoStack + 1] = {
        kind = "restore", targetId = id, prevSnap = cur, prevActive = prevActive, depth = depth,
    }
    T.active = id
    local wrote = persistTree(T)
    updateNativeUndo(T)
    markTreeChanged()
    log("restored node#%d prevActive=%d depth=%d", id, prevActive, depth)
    return true, displayNumber(T, id) or id, false, wrote
end

-- "Back to the previous checkpoint on the current path":
--  * if the board has moved away from the active checkpoint, return to that active checkpoint;
--  * if the board is exactly at the active checkpoint, go to its parent on the tree path.
local function restorePrevious(T)
    if T.active == 0 or not T.nodes[T.active] then return false, "no_active" end
    local activeNode = T.nodes[T.active]
    local cur = snapGrid(T)
    if not cur then return false, "snapshot" end
    if boardOnly(cur) ~= boardOnly(activeNode.snap) then
        local ok, id, same, wrote = restoreNode(T, T.active)
        if not ok then return false, id end
        return true, "restored", id, wrote
    end
    local parent = activeNode.parent
    if parent <= 0 or not T.nodes[parent] then return false, "no_parent" end
    local ok, id, same, wrote = restoreNode(T, parent)
    if not ok then return false, id end
    return true, "restored", id, wrote
end

local function undoCheckpoint(T)
    local op = T.undoStack[#T.undoStack]
    if not op then return false, "empty" end
    if op.kind == "save" then
        local ids = T.nodes[op.nodeId] and collectSubtree(T, op.nodeId) or {}
        local removed = {}
        for _, nid in ipairs(ids) do removed[nid] = true end
        local number = displayNumber(T, op.nodeId) or op.nodeId
        for _, nid in ipairs(ids) do T.nodes[nid] = nil end
        if removed[T.active] then T.active = op.prevActive end
        if T.active ~= 0 and not T.nodes[T.active] then T.active = 0 end
        T.undoStack[#T.undoStack] = nil
        persistTree(T)
        updateNativeUndo(T)
        markTreeChanged()
        log("undo save node#%d (display #%d), removed %d nodes", op.nodeId, number, #ids)
        return true, "save", number, #ids
    elseif op.kind == "delete" then
        for _, n in ipairs(op.nodes) do
            T.nodes[n.id] = { id = n.id, parent = n.parent, created = n.created, snap = n.snap }
        end
        T.active = op.prevActive
        if T.active ~= 0 and not T.nodes[T.active] then T.active = 0 end
        T.undoStack[#T.undoStack] = nil
        persistTree(T)
        updateNativeUndo(T)
        markTreeChanged()
        local number = displayNumber(T, op.rootId) or op.labelNumber or op.rootId
        log("undo delete node#%d (display #%d), restored %d nodes", op.rootId, number, #op.nodes)
        return true, "delete", number, #op.nodes
    elseif op.kind == "restore" then
        local ok, err = restoreSnapshot(T, op.prevSnap)
        if not ok then
            log("undo restore failed: %s", tostring(err))
            return false, "restore"
        end
        T.active = op.prevActive
        if T.active ~= 0 and not T.nodes[T.active] then T.active = 0 end
        T.undoStack[#T.undoStack] = nil
        persistTree(T)
        updateNativeUndo(T)
        markTreeChanged()
        local number = displayNumber(T, op.targetId) or op.targetId
        log("undo restore target#%d (display #%d) backToActive=%d", op.targetId, number, T.active)
        return true, "restore", number
    end
    return false, "unknown"
end

local function handleUndoRequest(T)
    local ok, kind, number, extra = undoCheckpoint(T)
    if ok then
        if kind == "save" then setToast(string.format("已撤销：保存存档点 #%d", number))
        elseif kind == "delete" then
            if extra and extra > 1 then setToast(string.format("已撤销：恢复存档点 #%d 及 %d 个子存档点", number, extra - 1))
            else setToast(string.format("已撤销：删除存档点 #%d", number)) end
        elseif kind == "restore" then setToast(string.format("已撤销：回到存档点 #%d", number)) end
    else
        updateNativeUndo(T)
        setToast("撤销失败（" .. tostring(kind) .. "）", "error")
    end
    return ok
end

-- ---------------------------------------------------------------------------------------
-- UMG helpers
-- ---------------------------------------------------------------------------------------
local C = {
    -- Palette sampled from the in-puzzle UI: light parchment button material, dark ink
    -- text, black FancyFonts. The translucent warm colours are only used for row states.
    ink = { R = 0.055, G = 0.045, B = 0.040, A = 1 },
    muted = { R = 0.34, G = 0.28, B = 0.22, A = 1 },
    accent = { R = 0.50, G = 0.20, B = 0.06, A = 1 },
    danger = { R = 0.58, G = 0.12, B = 0.10, A = 1 },
    dangerHover = { R = 0.76, G = 0.16, B = 0.12, A = 1 },
    rowActive = { R = 0.94, G = 0.74, B = 0.36, A = 0.38 },
    rowHover = { R = 0.94, G = 0.74, B = 0.36, A = 0.16 },
    rootRow = { R = 0.35, G = 0.25, B = 0.12, A = 0.10 },
    separator = { R = 0.30, G = 0.22, B = 0.14, A = 0.35 },
    transparent = { R = 0, G = 0, B = 0, A = 0 },
}

local TOOL_DEFS = {
    { key = "save", label = "保存存档点" },
    { key = "prev", label = "回到上一个存档点" },
    { key = "tree", label = "显示存档树" },
}
local TOOL_W, TOOL_H, TOOL_GAP = 228, 52, 14
local BAR_W = TOOL_W
local BAR_H = #TOOL_DEFS * TOOL_H + (#TOOL_DEFS - 1) * TOOL_GAP
local STACK_GAP_ABOVE = 18
local PANEL_W = 520
local PANEL_HEAD = 62
local ROW_H = 46
local PANEL_MAX_ROWS = 10
local TOAST_W = 264
local TOAST_H = 44
local TOAST_GAP = 10
local ACTION_W = 64
local ACTION_H = 34

local function newWidget(kind, tree)
    return StaticConstructObject(StaticFindObject("/Script/UMG." .. kind), tree)
end

local function canvasAdd(parent, obj, x, y, w, h, z)
    local slot = parent:AddChildToCanvas(obj)
    slot:SetPosition({ X = x, Y = y })
    slot:SetSize({ X = w, Y = h })
    slot:SetZOrder(z or 20)
    return slot
end

local function block(parent, tree, x, y, w, h, color, z)
    local o = newWidget("Border", tree)
    o:SetVisibility(3)
    o:SetBrushColor(color)
    canvasAdd(parent, o, x, y, w, h, z)
    return o
end

local function textLabel(tree, str, size, color, justify)
    local o = newWidget("TextBlock", tree)
    o:SetText(FText(str))
    o:SetVisibility(3)
    o.Font.Size = size
    o:SetFont(o.Font)
    o:SetColorAndOpacity({ SpecifiedColor = color, ColorUseRule = 0 })
    pcall(function() o:SetJustification(justify or 1) end)
    return o
end

local function fnameText(v)
    if type(v) == "userdata" then
        local ok, s = pcall(function() return v:ToString() end)
        if ok and type(s) == "string" then return s end
    end
    return tostring(v)
end

local function widgetName(w)
    local ok, v = pcall(function() return w:GetFName() end)
    if ok and v ~= nil then return fnameText(v) end
    return "?"
end

local function widgetClass(w)
    local ok, v = pcall(function() return w:GetClass():GetFName() end)
    if ok and v ~= nil then return fnameText(v) end
    return "?"
end

local function applyFancyFont(label, size)
    if V.btnFont then
        local ok = pcall(function()
            label:SetFont(V.btnFont)
            if size then
                label.Font.Size = size
                label:SetFont(label.Font)
            end
        end)
        if ok then return true end
    end
    return false
end

-- The target game style: the same UButton material and FancyFonts LabelText that the
-- game uses for Undo/Restart/Continue. The visual button is hit-test invisible; a
-- transparent CheckBox above it (the proven input route) handles edge-triggered clicks.
local function makeParchmentButton(tree, parent, x, y, w, h, z, text, fontSize, textColor)
    local btn = newWidget("Button", tree)
    btn:SetVisibility(3)
    if V.btnStyle then pcall(function() btn:SetStyle(V.btnStyle) end) end
    local label = nil
    if text ~= nil then
        label = textLabel(tree, text, fontSize or 18, textColor or C.ink, 1)
        applyFancyFont(label, fontSize or 18)
        local ok = pcall(function() btn:SetContent(label) end)
        if not ok then pcall(function() btn:AddChild(label) end) end
    end
    local slot = canvasAdd(parent, btn, x, y, w, h, z)
    return btn, label, slot
end

local function makeHit(tree, parent, x, y, w, h, z)
    local hit = newWidget("CheckBox", tree)
    hit.WidgetStyle.CheckBoxType = 1
    for _, name in ipairs({ "CheckedImage", "UncheckedImage", "CheckedHoveredImage", "UncheckedHoveredImage", "CheckedPressedImage", "UncheckedPressedImage" }) do
        local brush = hit.WidgetStyle[name]
        brush.DrawAs = 0
    end
    hit:SetVisibility(0)
    pcall(function() hit:SetIsChecked(false) end)
    canvasAdd(parent, hit, x, y, w, h, z)
    return hit
end

local function makeEntry(hit, label, normalFg, hoverFg, bg, normalBg, hoverBg)
    return {
        hit = hit, label = label, normalFg = normalFg, hoverFg = hoverFg,
        bg = bg, normalBg = normalBg, hoverBg = hoverBg, hover = nil,
    }
end

local function styleEntry(e)
    if not e or not e.hit or not valid(e.hit) then return end
    local hovered = false
    pcall(function() hovered = e.hit:IsHovered() end)
    if e.hover == hovered then return end
    e.hover = hovered
    if e.bg and valid(e.bg) and e.normalBg and e.hoverBg then
        pcall(function() e.bg:SetBrushColor(hovered and e.hoverBg or e.normalBg) end)
    end
    if e.label and valid(e.label) then
        pcall(function()
            e.label:SetColorAndOpacity({ SpecifiedColor = hovered and e.hoverFg or e.normalFg, ColorUseRule = 0 })
        end)
    end
end

local function findWidgetInTree(root, name)
    local found = nil
    local function walk(w)
        if found or not valid(w) then return end
        if widgetName(w) == name then found = w return end
        local okc, cnt = pcall(function() return w:GetChildrenCount() end)
        if okc and cnt and cnt > 0 then
            for i = 0, cnt - 1 do
                local okg, ch = pcall(function() return w:GetChildAt(i) end)
                if okg and valid(ch) then walk(ch) end
            end
        end
    end
    walk(root)
    return found
end

local function findButtonTemplate(ui)
    local topRoot = ui.WidgetTree.RootWidget
    for _, name in ipairs({ "UndoButton", "RestartButton", "ContinueButton", "CheckProgressButton", "ExitButton" }) do
        local outer = findWidgetInTree(topRoot, name)
        if not valid(outer) then
            local ok, direct = pcall(function() return ui[name] end)
            if ok and valid(direct) then outer = direct end
        end
        if valid(outer) then
            local okT, innerTree = pcall(function() return outer.WidgetTree end)
            if okT and innerTree and innerTree.RootWidget then
                local srcBtn, srcLabel = nil, nil
                local function walk(w)
                    if not valid(w) or (srcBtn and srcLabel) then return end
                    local cls = widgetClass(w)
                    if cls == "Button" and not srcBtn then srcBtn = w end
                    if cls == "TextBlock" then
                        local nm = widgetName(w)
                        if nm == "LabelText" or not srcLabel then srcLabel = w end
                    end
                    local okc, cnt = pcall(function() return w:GetChildrenCount() end)
                    if okc and cnt and cnt > 0 then
                        for i = 0, cnt - 1 do
                            local okg, ch = pcall(function() return w:GetChildAt(i) end)
                            if okg and valid(ch) then walk(ch) end
                        end
                    end
                end
                walk(innerTree.RootWidget)
                if srcBtn and srcLabel then return srcBtn, srcLabel end
            end
        end
    end
    return nil, nil
end

local function panelTop()
    if V.panelRoot and valid(V.panelRoot) and V.panelH > 0 then
        local y = V.barY - 12 - V.panelH
        if y < 12 then y = 12 end
        if y + V.panelH > V.screenH - 12 then y = math.max(12, V.screenH - 12 - V.panelH) end
        return y
    end
    return nil
end

local function positionToast()
    if not (V.toastSlot and V.screenW and V.screenH) then return end
    local tx = math.floor(V.barX + (BAR_W - TOAST_W) / 2 + 0.5)
    if tx + TOAST_W > V.screenW - 8 then tx = math.max(8, V.screenW - 8 - TOAST_W) end
    if tx < 8 then tx = 8 end
    local ty = V.barY - TOAST_H - TOAST_GAP
    local py = panelTop()
    if py then ty = py - TOAST_H - TOAST_GAP end
    if ty < 12 then ty = 12 end
    pcall(function()
        V.toastSlot:SetPosition({ X = tx, Y = ty })
        V.toastSlot:SetSize({ X = TOAST_W, Y = TOAST_H })
    end)
end

local function positionPanel()
    if not V.panelRoot or not valid(V.panelRoot) or not V.panelSlot then
        positionToast()
        return
    end
    if not V.screenW or not V.screenH then return end
    local x = V.barX + BAR_W - PANEL_W
    if x < 12 then x = 12 end
    local y = panelTop() or 12
    pcall(function()
        V.panelSlot:SetPosition({ X = x, Y = y })
        V.panelSlot:SetSize({ X = PANEL_W, Y = V.panelH })
    end)
    positionToast()
end

local function rebuildPanel()
    if V.panelRoot and valid(V.panelRoot) then
        pcall(function() V.panelRoot:RemoveFromParent() end)
    end
    V.panelRoot = nil
    V.panelSlot = nil
    V.panelHits = {}
    V.panelH = 0
    positionToast()
    if not (S and V.treeOpen and V.root and valid(V.root) and V.tree) then return end
    local tree = V.tree
    local rows, totalNodes = buildTreeRows(S)
    local totalPages = math.max(1, math.ceil(#rows / PANEL_MAX_ROWS))
    if V.page < 1 then V.page = 1 end
    if V.page > totalPages then V.page = totalPages end
    local startIdx = (V.page - 1) * PANEL_MAX_ROWS + 1
    local finishIdx = math.min(#rows, startIdx + PANEL_MAX_ROWS - 1)
    local shown = math.max(0, finishIdx - startIdx + 1)
    local hasFooter = totalPages > 1
    local footerH = hasFooter and 50 or 16
    local H = PANEL_HEAD + shown * ROW_H + footerH
    V.panelH = H

    local panel = newWidget("CanvasPanel", tree)
    panel:SetVisibility(4)
    local pslot = V.root:AddChildToCanvas(panel)
    pslot:SetZOrder(85)
    pslot:SetSize({ X = PANEL_W, Y = H })
    V.panelRoot = panel
    V.panelSlot = pslot

    -- Parchment card: the game's own UI button material, nine-sliced to this size.
    makeParchmentButton(tree, panel, 0, 0, PANEL_W, H, 0, nil)

    local title = textLabel(tree, string.format("存档树  ·  %d 个存档", totalNodes), 22, C.ink, 0)
    applyFancyFont(title, 22)
    canvasAdd(panel, title, 24, 16, PANEL_W - 98, 36, 3)

    local _, closeLabel = makeParchmentButton(tree, panel, PANEL_W - 60, 14, 42, 34, 10, "×", 22, C.ink)
    local closeHit = makeHit(tree, panel, PANEL_W - 60, 14, 42, 34, 30)
    local hits = {}
    local ce = makeEntry(closeHit, closeLabel, C.ink, C.accent)
    hits[#hits + 1] = { kind = "close", hit = closeHit, entry = ce }

    block(panel, tree, 22, PANEL_HEAD - 8, PANEL_W - 44, 1, C.separator, 3)

    local AW, AH = ACTION_W, ACTION_H
    local TEXT_W = PANEL_W - 24 - 8 - (AW + 18)
    for idx = startIdx, finishIdx do
        local row = rows[idx]
        local ri = idx - startIdx + 1
        local ry = PANEL_HEAD + (ri - 1) * ROW_H
        if row.kind == "root" then
            block(panel, tree, 16, ry + 2, PANEL_W - 32, ROW_H - 5, C.rootRow, 4)
            local lbl = textLabel(tree, "起点（本关初始）", 16, C.muted, 0)
            applyFancyFont(lbl, 16)
            canvasAdd(panel, lbl, 24, ry + 10, PANEL_W - 48, ROW_H - 12, 6)
        else
            local node = S.nodes[row.id]
            local active = (S.active == row.id)
            local normalBg = active and C.rowActive or C.transparent
            local hoverBg = active and C.rowActive or C.rowHover
            local rowBg = block(panel, tree, 16, ry + 2, PANEL_W - 32, ROW_H - 5, normalBg, 4)
            local when = os.date("%H:%M", node.created or os.time())
            local text = row.prefix .. (active and "● " or "") .. "存档 #" .. row.number .. "  " .. when
            local lbl = textLabel(tree, text, 16, active and C.accent or C.ink, 0)
            applyFancyFont(lbl, 16)
            canvasAdd(panel, lbl, 24, ry + 10, TEXT_W, ROW_H - 12, 6)

            local ay = ry + 6
            local delX = PANEL_W - 18 - AW

            -- Clicking anywhere on the checkpoint row (text/left area) returns to it.
            -- The row target stops exactly where the Delete button target begins.
            local rowHit = makeHit(tree, panel, 16, ry + 2, delX - 16, ROW_H - 5, 15)
            local rowEntry = makeEntry(rowHit, lbl, active and C.accent or C.ink, C.accent, rowBg, normalBg, hoverBg)
            hits[#hits + 1] = { kind = "restore", nodeId = row.id, hit = rowHit, entry = rowEntry }

            local _, dLabel = makeParchmentButton(tree, panel, delX, ay, AW, AH, 10, "删除", 15, C.danger)
            local dHit = makeHit(tree, panel, delX, ay, AW, AH, 30)
            hits[#hits + 1] = { kind = "delete", nodeId = row.id, hit = dHit, entry = makeEntry(dHit, dLabel, C.danger, C.dangerHover) }
        end
    end

    if hasFooter then
        local fy = PANEL_HEAD + shown * ROW_H + 9
        local pageLabel = textLabel(tree, string.format("第 %d / %d 页", V.page, totalPages), 15, C.muted, 0)
        applyFancyFont(pageLabel, 15)
        canvasAdd(panel, pageLabel, 24, fy + 5, 180, 28, 6)

        local bw, bh = 82, 32
        local nextX = PANEL_W - 20 - bw
        local prevX = nextX - 8 - bw
        if V.page > 1 then
            local _, l = makeParchmentButton(tree, panel, prevX, fy, bw, bh, 10, "上一页", 15, C.ink)
            local h = makeHit(tree, panel, prevX, fy, bw, bh, 30)
            hits[#hits + 1] = { kind = "pagePrev", hit = h, entry = makeEntry(h, l, C.ink, C.accent) }
        end
        if V.page < totalPages then
            local _, l = makeParchmentButton(tree, panel, nextX, fy, bw, bh, 10, "下一页", 15, C.ink)
            local h = makeHit(tree, panel, nextX, fy, bw, bh, 30)
            hits[#hits + 1] = { kind = "pageNext", hit = h, entry = makeEntry(h, l, C.ink, C.accent) }
        end
    end

    V.panelHits = hits
    positionPanel()
end

local function refreshTreeButtonStyle()
    local b = V.buttons[3]
    if not b then return end
    b.normalFg = V.treeOpen and C.accent or C.ink
    b.hover = nil
    styleEntry(b)
end

local function buildOverlay(ui)
    local tree = ui.WidgetTree
    local rootWidget = tree.RootWidget
    local srcBtn, srcLabel = findButtonTemplate(ui)
    V.btnStyle = srcBtn and srcBtn.WidgetStyle or nil
    V.btnFont = srcLabel and srcLabel.Font or nil
    if not srcBtn then log("warning: no game button template found, using default UButton style") end

    local dw = findWidgetInTree(rootWidget, "DifficultyWidget")
    if not valid(dw) then
        local ok, direct = pcall(function() return ui.DifficultyWidget end)
        if ok and valid(direct) then dw = direct end
    end
    V.difficultyWidget = dw
    V.diffW, V.diffH = 269, 78
    if valid(dw) then
        pcall(function()
            local ds = dw:GetDesiredSize()
            if ds and ds.X and ds.Y and ds.X > 0 and ds.Y > 0 then
                V.diffW, V.diffH = ds.X, ds.Y
            end
        end)
    end

    local root = newWidget("CanvasPanel", tree)
    root:SetVisibility(4)
    local slot = rootWidget:AddChildToCanvas(root)
    slot:SetPosition({ X = 0, Y = 0 })
    slot:SetSize({ X = 1920, Y = 1080 })
    slot:SetZOrder(60)
    V.root = root
    V.rootSlot = slot
    V.tree = tree
    V.buttons = {}
    V.panelRoot = nil
    V.panelSlot = nil
    V.panelHits = {}
    V.panelH = 0

    local bar = newWidget("CanvasPanel", tree)
    bar:SetVisibility(4)
    V.barRoot = bar
    V.barSlot = root:AddChildToCanvas(bar)
    V.barSlot:SetPosition({ X = 0, Y = 0 })
    V.barSlot:SetSize({ X = BAR_W, Y = BAR_H })
    V.barSlot:SetZOrder(90)

    for i, def in ipairs(TOOL_DEFS) do
        local bx, by = 0, (i - 1) * (TOOL_H + TOOL_GAP)
        local btn, label = makeParchmentButton(tree, bar, bx, by, TOOL_W, TOOL_H, 10, def.label, 18, C.ink)
        local hit = makeHit(tree, bar, bx, by, TOOL_W, TOOL_H, 30)
        local entry = makeEntry(hit, label, C.ink, C.accent)
        entry.def = def
        entry.button = btn
        V.buttons[i] = entry
    end

    local tBg, tLabel, tSlot = makeParchmentButton(tree, root, 0, 0, TOAST_W, TOAST_H, 95, "", 15, C.ink)
    pcall(function() tLabel:SetAutoWrapText(true) end)
    V.toastBg = tBg
    V.toast = tLabel
    V.toastSlot = tSlot
    V.toastText = ""
    V.toastUntil = 0
    tBg:SetVisibility(2)
    V.treeOpen = false
    V.panelDirty = false
    refreshTreeButtonStyle()
    log("overlay built: game style=%s fancy font=%s difficulty=%.0fx%.0f",
        tostring(V.btnStyle ~= nil), tostring(V.btnFont ~= nil), V.diffW, V.diffH)
end

local function destroyOverlay()
    if V.panelRoot and valid(V.panelRoot) then pcall(function() V.panelRoot:RemoveFromParent() end) end
    V.panelRoot = nil
    V.panelSlot = nil
    V.panelHits = {}
    V.panelH = 0
    if V.root and valid(V.root) then pcall(function() V.root:RemoveFromParent() end) end
    V.root = nil
    V.rootSlot = nil
    V.barRoot = nil
    V.barSlot = nil
    V.buttons = {}
    V.toast = nil
    V.toastBg = nil
    V.toastSlot = nil
    V.toastText = ""
    V.toastUntil = 0
    V.treeOpen = false
    V.panelDirty = false
    V.tree = nil
    V.screenW = nil
    V.screenH = nil
    V.btnStyle = nil
    V.btnFont = nil
    V.difficultyWidget = nil
    V.diffW, V.diffH = 269, 78
    V.layoutKey = nil
end

local function updateLayout(ui)
    if not V.root or not valid(V.root) then return end
    local ok, ly = pcall(StaticFindObject, "/Script/UMG.Default__WidgetLayoutLibrary")
    if not ok or not ly then return end
    local ok1, vs = pcall(function() return ly:GetViewportSize(ui) end)
    local ok2, sc = pcall(function() return ly:GetViewportScale(ui) end)
    if not (ok1 and ok2 and vs and sc and sc > 0) then return end
    local w = vs.X / sc
    local h = vs.Y / sc
    if valid(V.difficultyWidget) then
        pcall(function()
            local ds = V.difficultyWidget:GetDesiredSize()
            if ds and ds.X and ds.Y and ds.X > 0 and ds.Y > 0 then
                V.diffW, V.diffH = ds.X, ds.Y
            end
        end)
    end
    local key = string.format("%.2f,%.2f,%.2f,%.2f", w, h, V.diffW, V.diffH)
    if V.layoutKey == key then return end
    V.layoutKey = key
    V.screenW = w
    V.screenH = h

    -- Toolbar: three separate parchment buttons, vertically stacked, horizontally centered
    -- above the bottom-right DifficultyWidget, with the bottom button clear of it.
    local bx = math.floor(w - V.diffW / 2 - BAR_W / 2 + 0.5)
    local by = math.floor(h - V.diffH - STACK_GAP_ABOVE - BAR_H + 0.5)
    if bx < 12 then bx = 12 end
    if bx + BAR_W > w - 8 then bx = math.max(8, w - 8 - BAR_W) end
    if by < 12 then by = 12 end
    V.barX = bx
    V.barY = by
    V.barW = BAR_W
    V.barH = BAR_H

    pcall(function()
        V.rootSlot:SetSize({ X = w, Y = h })
        V.barSlot:SetPosition({ X = bx, Y = by })
        V.barSlot:SetSize({ X = BAR_W, Y = BAR_H })
    end)
    positionPanel()
    positionToast()
    log("layout screen=%sx%s difficulty=%.0fx%.0f buttons=%s,%s",
        tostring(w), tostring(h), V.diffW, V.diffH, tostring(bx), tostring(by))
end

local function updateHover()
    for _, b in ipairs(V.buttons) do styleEntry(b) end
    for _, item in ipairs(V.panelHits) do
        if item.entry then styleEntry(item.entry) end
    end
end

-- ---------------------------------------------------------------------------------------
-- actions triggered by UI
-- ---------------------------------------------------------------------------------------
local function handleToolbar(key)
    if not S then return end
    if key == "save" then
        local ok, number, wrote = saveCheckpoint(S)
        if ok then
            setToast(string.format("已保存存档点 #%d", number))
            if wrote == false then setToast(string.format("已保存 #%d，但写入存档树失败", number), "error") end
        elseif number == "snapshot" then
            setToast("保存失败：无法读取当前局面", "error")
        else
            setToast("保存失败（" .. tostring(number) .. "）", "error")
        end
    elseif key == "prev" then
        local ok, res, number, wrote = restorePrevious(S)
        if ok then
            setToast(string.format("已回到存档点 #%d", number))
            if wrote == false then setToast(string.format("已回到 #%d，但写入存档树失败", number), "error") end
        elseif res == "no_parent" or res == "no_active" then
            setToast("当前路径上没有上一个存档点")
        elseif res == "snapshot" then
            setToast("无法读取当前局面", "error")
        elseif res == "restore" then
            setToast("无法回到存档点（数据不匹配）", "error")
        else
            setToast("操作失败（" .. tostring(res) .. "）", "error")
        end
    elseif key == "tree" then
        V.treeOpen = not V.treeOpen
        V.panelDirty = true
        refreshTreeButtonStyle()
    end
end

local function isChecked(hit)
    if not hit or not valid(hit) then return false end
    local ok, v = pcall(function() return hit:IsChecked() end)
    return ok and v
end

local function resetHit(hit)
    if hit and valid(hit) then pcall(function() hit:SetIsChecked(false) end) end
end

local function handleClicks()
    for _, b in ipairs(V.buttons) do
        if isChecked(b.hit) then
            resetHit(b.hit)
            handleToolbar(b.def.key)
            return
        end
    end
    if not (S and V.treeOpen) then return end
    local list = V.panelHits
    for i = 1, #list do
        local item = list[i]
        if isChecked(item.hit) then
            resetHit(item.hit)
            if item.kind == "close" then
                V.treeOpen = false
                V.panelDirty = true
                refreshTreeButtonStyle()
            elseif item.kind == "restore" then
                local ok, number, same, wrote = restoreNode(S, item.nodeId)
                if ok then
                    if same then setToast(string.format("已经在存档点 #%d", number))
                    else setToast(string.format("已回到存档点 #%d", number)) end
                    if wrote == false then setToast(string.format("已回到 #%d，但写入存档树失败", number), "error") end
                elseif number == "restore" then
                    setToast("无法回到该存档点（数据不匹配）", "error")
                else
                    setToast("操作失败（" .. tostring(number) .. "）", "error")
                end
            elseif item.kind == "delete" then
                local ok, number, count, wrote = deleteNode(S, item.nodeId)
                if ok then
                    if count > 1 then
                        setToast(string.format("已删除存档点 #%d 及其 %d 个子存档点（可按撤销键恢复）", number, count - 1))
                    else
                        setToast(string.format("已删除存档点 #%d（可按撤销键恢复）", number))
                    end
                    if wrote == false then setToast(string.format("已删除 #%d，但写入存档树失败", number), "error") end
                else
                    setToast("删除失败（" .. tostring(number) .. "）", "error")
                end
            elseif item.kind == "pagePrev" then
                V.page = math.max(1, V.page - 1)
                V.panelDirty = true
            elseif item.kind == "pageNext" then
                V.page = V.page + 1
                V.panelDirty = true
            end
            return
        end
    end
end

-- ---------------------------------------------------------------------------------------
-- session lifecycle
-- ---------------------------------------------------------------------------------------
local function attachSession(ui, cube)
    local grid = cube.PuzzleGrid
    if not valid(grid) then return end
    local okId, puzzleId = pcall(function()
        return cube.PuzzleDirectory:ToString() .. "/" .. cube.PuzzleFile:ToString()
    end)
    if not okId or not puzzleId or puzzleId == "/" or puzzleId == "" then return end
    local size = nil
    pcall(function() size = cube:GetGridSize() end)
    local gw = size and math.floor(size.X or 0) or 0
    local gh = size and math.floor(size.Y or 0) or 0
    local scope = computeScope(cube)
    local safeScope = tostring(scope):gsub("[^%w_%-]", "_")
    local key = fnv1a(puzzleId .. "@" .. gw .. "x" .. gh)
    local path = savedDir .. "CheckpointTree-" .. safeScope .. "-" .. key .. ".ct"
    local T = {
        grid = grid, gridAddr = grid:GetAddress(),
        cube = cube, cubeAddr = cube:GetAddress(),
        ui = ui, uiAddr = ui:GetAddress(),
        puzzleId = puzzleId, scope = scope, key = key, path = path,
        nodes = {}, nextId = 1, active = 0, undoStack = {}, lastRequests = 0,
    }
    loadTree(T)
    S = T
    V.page = 1
    V.treeOpen = false
    V.panelDirty = false
    buildOverlay(ui)
    updateLayout(ui)
    local baseline = pollUndoRequests()
    S.lastRequests = baseline or 0
    updateNativeUndo(S)
    log("session attached puzzle=%s scope=%s key=%s grid=0x%x nodes=%d active=%d path=%s",
        puzzleId, tostring(scope), key, T.gridAddr, countNodes(T), T.active, path)
end

local function detachSession(reason)
    if not S then return end
    native("setundo 0 -1")
    destroyOverlay()
    log("session detached: %s", tostring(reason))
    S = nil
end

-- ---------------------------------------------------------------------------------------
-- main tick
-- ---------------------------------------------------------------------------------------
local function tick()
    if not NATIVE_READY then return end
    local ui = FindFirstOf("PuzzleUIWidget")
    local usable = valid(ui) and ui:IsInViewport() and ui:GetVisibility() ~= 1 and ui:GetVisibility() ~= 2
    if not usable then
        if S then detachSession("puzzle UI hidden") end
        return
    end
    local cube = ui.CurrentPuzzleCube
    if not valid(cube) or ui.bInEditMode then
        if S then detachSession("no cube / editor") end
        return
    end
    if not S then
        attachSession(ui, cube)
        if not S then return end
    elseif S.cubeAddr ~= cube:GetAddress() or S.uiAddr ~= ui:GetAddress() then
        detachSession("puzzle changed")
        attachSession(ui, cube)
        if not S then return end
    end

    local now = os.clock()
    if now >= V.nextPoll then
        V.nextPoll = now + 0.045
        local n = pollUndoRequests()
        if n then
            if n > S.lastRequests then
                local delta = n - S.lastRequests
                S.lastRequests = n
                for _ = 1, delta do
                    if S then handleUndoRequest(S) end
                end
            elseif n < S.lastRequests then
                S.lastRequests = n
            end
        end
    end

    updateLayout(ui)
    if V.panelDirty then
        V.panelDirty = false
        rebuildPanel()
    end
    updateHover()
    handleClicks()
    if V.toastUntil > 0 and os.clock() >= V.toastUntil then setToast(nil) end
end

local function safeTick()
    local ok, err = pcall(tick)
    if not ok then
        local now = os.clock()
        if not V.lastErrorAt or now - V.lastErrorAt > 2 then
            V.lastErrorAt = now
            log("tick error: %s", tostring(err))
            pcall(function() print(debug.traceback() .. "\n") end)
        end
    end
end

-- ---------------------------------------------------------------------------------------
-- boot
-- ---------------------------------------------------------------------------------------
if cp then
    local initResp = native("init")
    log("native init -> %s", tostring(initResp))
    NATIVE_READY = initResp ~= nil and initResp:sub(1, 2) == "OK"
else
    log("cp_native.dll could not be loaded from %s", scriptDir .. "\\cp_native.dll")
end

if NATIVE_READY then
    LoopInGameThreadWithDelay(30, safeTick)
    log("CheckpointTree loaded (1.2.0).")
else
    log("CheckpointTree disabled: native bridge unavailable or game build changed.")
end
