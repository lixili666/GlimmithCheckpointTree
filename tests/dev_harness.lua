
-- ======================================================================================
-- DEVELOPMENT HARNESS ONLY (appended to the deployed main.lua during testing)
-- ======================================================================================
do
    local DEV = { stage = 0, nextAt = os.clock() + 2.5, targetSuffix = "/Zone1/1-single-shape/0049.puz", lastCmd = "" }
    local function devLog(fmt, ...) log("[DEV] " .. string.format(fmt, ...)) end
    do
        local tf = io.open(bridgeDir .. "\\devtarget.txt", "rb")
        if tf then
            local t = (tf:read("*a") or ""):gsub("[\r\n]+", ""):gsub("^%s+", ""):gsub("%s+$", "")
            tf:close()
            if t ~= "" then DEV.targetSuffix = t end
        end
        devLog("target=%s", DEV.targetSuffix)
    end
    local playFn = "BndEvt__WBP_MainMenu_PlayButton_K2Node_ComponentBoundEvent_4_OnButtonClickedEvent__DelegateSignature"
    local slotFn = "BndEvt__WBP_MainMenu_Button_80_K2Node_ComponentBoundEvent_0_OnButtonClickedEvent__DelegateSignature"

    local function devFindCube(suffix)
        local ok, list = pcall(FindAllOf, "PuzzleCube_C")
        if not ok or not list then return nil end
        for _, cube in ipairs(list) do
            if valid(cube) then
                local ok2, file = pcall(function() return cube.PuzzleFile:ToString() end)
                local ok3, dir = pcall(function() return cube.PuzzleDirectory:ToString() end)
                if ok2 and ok3 then
                    local id = dir .. "/" .. file
                    if id:sub(-#suffix) == suffix then return cube, id end
                end
            end
        end
    end

    local function devBoardHash(snap)
        local h = 2166136261
        local body = boardOnly(snap) or ""
        for i = 1, #body do h = ((h ~ body:byte(i)) * 16777619) & 0xffffffff end
        return ("%08X"):format(h)
    end

    local function devTreeString(T)
        local parts = {}
        local ids = {}
        for id in pairs(T.nodes) do ids[#ids + 1] = id end
        table.sort(ids)
        for _, id in ipairs(ids) do
            local n = T.nodes[id]
            parts[#parts + 1] = string.format("%d:%d", id, n.parent)
        end
        return table.concat(parts, ",")
    end

    local function devToText(v)
        if type(v) == "userdata" then
            local ok, s = pcall(function() return v:ToString() end)
            if ok and type(s) == "string" then return s end
            local ok2, g = pcall(function() return v:get() end)
            if ok2 and g ~= nil and g ~= v then return devToText(g) end
            return tostring(v)
        end
        return tostring(v)
    end

    local function devWidgetText(widget)
        local text = ""
        local ok = pcall(function() text = devToText(widget:GetText()) end)
        if not ok or text == "" then pcall(function() text = devToText(widget.Text) end) end
        return text:gsub("[\r\n]+", " ")
    end

    local function devWidgetInfo(widget, index, source)
        if not valid(widget) then return "invalid" end
        local name, cls, vis = "?", "?", "?"
        local okN, n1 = pcall(function() return widget:GetFName() end)
        if okN and n1 then name = devToText(n1) end
        if name == "?" then pcall(function() name = widget:GetFullName() end) end
        local okC, c1 = pcall(function() return widget:GetClass():GetFName() end)
        if okC and c1 then cls = devToText(c1) end
        if cls == "?" then pcall(function() cls = widget:GetClass():GetFullName() end) end
        pcall(function() vis = tostring(widget:GetVisibility()) end)
        local text = ""
        if type(cls) == "string" and (cls:find("TextBlock", 1, true) or cls:find("Text", 1, true) or cls:find("Label", 1, true)) then
            text = devWidgetText(widget)
        end
        local parents = {}
        local cur = widget
        for _ = 1, 10 do
            local okp, par = pcall(function() return cur:GetParent() end)
            if okp and valid(par) then
                local okpn, pn = pcall(function() return par:GetFName() end)
                parents[#parents + 1] = okpn and devToText(pn) or "?"
                cur = par
            else
                break
            end
        end
        return string.format("%s %s | %s | %s | vis=%s | addr=0x%x | parents=%s | text=%s",
            source or "-", tostring(index or "?"), name, cls, vis, widget:GetAddress(),
            table.concat(parents, "<"), text)
    end

    local function devDumpWidgets()
        if not S then devLog("uidump no_session"); return end
        local outPath = bridgeDir .. "\\uidump.txt"
        local f = io.open(outPath, "wb")
        if not f then devLog("uidump cannot open %s", outPath); return end
        local function out(s) f:write(s .. "\n") end
        local okAll, errAll = pcall(function()
            local ui = S.ui
            local tree = ui.WidgetTree
            local root = tree.RootWidget
            out("UI " .. ui:GetFullName())
            out("TREE " .. tree:GetFullName())
            out("ROOT " .. devWidgetInfo(root, 0, "root"))
            local all = tree.AllWidgets
            out("ALLWIDGETS type=" .. type(all) .. " value=" .. tostring(all))
            local okU, u = pcall(function() return all:get() end)
            out("ALLWIDGETS get ok=" .. tostring(okU) .. " type=" .. type(u) .. " value=" .. tostring(u))
            if okU and u ~= nil then all = u end
            local seen, count = {}, 0
            local function add(widget, source)
                if not valid(widget) then return end
                local addr = widget:GetAddress()
                if seen[addr] then return end
                seen[addr] = true
                count = count + 1
                out(devWidgetInfo(widget, count, source))
            end
            local okA, errA = pcall(function()
                if type(all) == "table" then
                    for i, w in ipairs(all) do add(w, "all") end
                elseif all then
                    local okNum, cnt = pcall(function() return all:GetArrayNum() end)
                    out("ALLWIDGETS GetArrayNum ok=" .. tostring(okNum) .. " cnt=" .. tostring(cnt))
                    if okNum and cnt then
                        for i = 0, cnt - 1 do
                            local okI, e = pcall(function() return all[i + 1] end)
                            if not okI or e == nil then okI, e = pcall(function() return all[i] end) end
                            if okI and e ~= nil then
                                local w = e
                                if type(e) == "userdata" and e.get then
                                    local okG, g = pcall(function() return e:get() end)
                                    if okG and g ~= nil then w = g end
                                end
                                add(w, "all")
                            end
                        end
                    else
                        all:ForEach(function(i, e)
                            local w = e
                            if type(e) == "userdata" and e.get then w = e:get() end
                            add(w, "all")
                        end)
                    end
                end
            end)
            out("ALLWIDGETS iterate ok=" .. tostring(okA) .. " err=" .. tostring(errA))
            local function walk(widget, depth)
                if not valid(widget) or depth > 30 then return end
                add(widget, "walk" .. depth)
                local okc, cnt = pcall(function() return widget:GetChildrenCount() end)
                if okc and cnt and cnt > 0 then
                    for i = 0, cnt - 1 do
                        local okg, ch = pcall(function() return widget:GetChildAt(i) end)
                        if okg and valid(ch) then walk(ch, depth + 1) end
                    end
                end
            end
            local okW, errW = pcall(walk, root, 0)
            out("WALK ok=" .. tostring(okW) .. " err=" .. tostring(errW))
            out("TOTAL " .. count)
            local okG, gerr = pcall(function()
                local g = root:GetCachedGeometry()
                out("GEOM type=" .. type(g) .. " value=" .. tostring(g))
                local okp, pos = pcall(function() return g:GetAbsolutePosition() end)
                local oks, sz = pcall(function() return g:GetLocalSize() end)
                out("GEOM pos ok=" .. tostring(okp) .. " val=" .. tostring(pos) .. " size ok=" .. tostring(oks) .. " val=" .. tostring(sz))
            end)
            out("GEOMTEST ok=" .. tostring(okG) .. " err=" .. tostring(gerr))
            devLog("uidump wrote %d widgets to %s", count, outPath)
        end)
        if not okAll then out("DUMP ERROR " .. tostring(errAll)); devLog("uidump error: %s", tostring(errAll)) end
        f:close()
    end

    local function devObjName(v)
        if type(v) == "userdata" or type(v) == "table" then
            local ok, s = pcall(function() return v:GetFullName() end)
            if ok and type(s) == "string" then return s end
        end
        return tostring(v)
    end

    local function devSummarizeTable(label, t, depth, maxDepth)
        local lines = {}
        local function add(indent, s) lines[#lines + 1] = indent .. s end
        local function rec(prefix, value, d)
            if d > maxDepth then add(prefix, "...") return end
            if type(value) ~= "table" then
                add(prefix, tostring(value))
                return
            end
            local keys = {}
            for k, _ in pairs(value) do keys[#keys + 1] = k end
            table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
            for _, k in ipairs(keys) do
                local v = value[k]
                local tv = type(v)
                if tv == "table" then
                    add(prefix .. tostring(k) .. ":", "")
                    rec(prefix .. "  ", v, d + 1)
                elseif tv == "userdata" then
                    add(prefix .. tostring(k) .. " = " .. devObjName(v), "")
                elseif tv == "string" then
                    add(prefix .. tostring(k) .. " = \"" .. v .. "\"", "")
                elseif tv == "number" or tv == "boolean" then
                    add(prefix .. tostring(k) .. " = " .. tostring(v), "")
                else
                    add(prefix .. tostring(k) .. " = <" .. tv .. ">", "")
                end
            end
        end
        rec("  ", t, depth or 0)
        return lines
    end

    local function devBrushSummary(brush)
        if type(brush) ~= "table" then return tostring(brush) end
        local parts = {}
        for _, k in ipairs({ "DrawAs", "Tiling", "Mirroring", "ImageSize", "Margin", "TintColor", "ResourceObject", "ResourceName" }) do
            local v = brush[k]
            if v ~= nil then
                if type(v) == "table" then
                    local sub = {}
                    for k2, v2 in pairs(v) do
                        if type(v2) == "number" or type(v2) == "boolean" or type(v2) == "string" then sub[#sub + 1] = tostring(k2) .. "=" .. tostring(v2) end
                    end
                    table.sort(sub)
                    parts[#parts + 1] = k .. "={" .. table.concat(sub, ",") .. "}"
                elseif type(v) == "userdata" then
                    parts[#parts + 1] = k .. "=" .. devObjName(v)
                else
                    parts[#parts + 1] = k .. "=" .. tostring(v)
                end
            end
        end
        return table.concat(parts, "; ")
    end

    local function devColorStr(v, depth)
        depth = depth or 0
        if v == nil then return "nil" end
        if type(v) ~= "userdata" and type(v) ~= "table" then return tostring(v) end
        if depth > 2 then return "..." end
        local parts = {}
        for _, k in ipairs({ "R", "G", "B", "A" }) do
            local ok, x = pcall(function() return v[k] end)
            if ok and x ~= nil then parts[#parts + 1] = k .. "=" .. string.format("%.3f", x) end
        end
        if #parts > 0 then return "{" .. table.concat(parts, ",") .. "}" end
        local ok, sc = pcall(function() return v.SpecifiedColor end)
        if ok and sc ~= nil then return "SpecifiedColor=" .. devColorStr(sc, depth + 1) end
        local ok2, rc = pcall(function() return v.ReinterpretedColor end)
        if ok2 and rc ~= nil then return "ReinterpretedColor=" .. devColorStr(rc, depth + 1) end
        return tostring(v)
    end

    local function devBrushDetail(out, br, tag)
        if br == nil then out("    " .. tag .. " = nil") return end
        local parts = {}
        for _, k in ipairs({ "DrawAs", "Tiling", "Mirroring", "ResourceName" }) do
            local ok, v = pcall(function() return br[k] end)
            if ok and v ~= nil then parts[#parts + 1] = k .. "=" .. tostring(v) end
        end
        local okr, ro = pcall(function() return br.ResourceObject end)
        if okr and ro ~= nil then parts[#parts + 1] = "ResourceObject=" .. devObjName(ro) end
        local okt, tc = pcall(function() return br.TintColor end)
        if okt and tc ~= nil then parts[#parts + 1] = "TintColor=" .. devColorStr(tc) end
        local oki, isz = pcall(function() return br.ImageSize end)
        if oki and isz ~= nil then
            local ox, x = pcall(function() return isz.X end)
            local oy, y = pcall(function() return isz.Y end)
            if ox and oy then parts[#parts + 1] = string.format("ImageSize=%.1fx%.1f", x, y) end
        end
        local okm, m = pcall(function() return br.Margin end)
        if okm and m ~= nil then
            local vals = {}
            for _, k in ipairs({ "Left", "Top", "Right", "Bottom" }) do
                local okv, v = pcall(function() return m[k] end)
                if okv and v ~= nil then vals[#vals + 1] = k .. "=" .. string.format("%.1f", v) end
            end
            if #vals > 0 then parts[#parts + 1] = "Margin={" .. table.concat(vals, ",") .. "}" end
        end
        out("    " .. tag .. " = " .. table.concat(parts, "; "))
    end

    local function devFindWidget(name, rootOpt)
        local found = nil
        local root = rootOpt
        if not root then
            if not S then return nil end
            root = S.ui.WidgetTree.RootWidget
        end
        local function walk(w)
            if found or not valid(w) then return end
            local okn, n = pcall(function() return devToText(w:GetFName()) end)
            if okn and n == name then found = w return end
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

    local function devProbeWidget(name)
        if not S then devLog("wprobe no_session"); return end
        local w = devFindWidget(name)
        if not w and S.ui then
            local ok, direct = pcall(function() return S.ui[name] end)
            if ok and valid(direct) then w = direct end
        end
        local outPath = bridgeDir .. "\\wprobe_" .. name .. ".txt"
        local f = io.open(outPath, "wb")
        if not f then devLog("wprobe cannot open"); return end
        local function out(s) f:write(tostring(s) .. "\n") end
        if not w then out("NOT FOUND " .. name) f:close() devLog("wprobe %s not found", name) return end
        out("WIDGET " .. devWidgetInfo(w, 0, "probe"))
        local okG, g = pcall(function() return w:GetCachedGeometry() end)
        out("GEOMETRY ok=" .. tostring(okG) .. " type=" .. type(g))
        if okG and type(g) == "table" then
            for _, line in ipairs(devSummarizeTable("geom", g, 0, 3)) do out(line) end
        else
            out("GEOMETRY value=" .. tostring(g))
        end
        local okD, ds = pcall(function() return w:GetDesiredSize() end)
        out("DESIRED ok=" .. tostring(okD) .. " type=" .. type(ds) .. " value=" .. tostring(ds))
        if okD and type(ds) == "table" then
            for _, line in ipairs(devSummarizeTable("desired", ds, 0, 2)) do out(line) end
        end
        for _, meth in ipairs({ "GetPaintSpaceGeometry", "GetTickSpaceGeometry" }) do
            local okM, mg = pcall(function() return w[meth](w) end)
            out(meth .. " ok=" .. tostring(okM) .. " type=" .. type(mg) .. " value=" .. tostring(mg))
        end
        local okRT, rt = pcall(function() return w.RenderTransform end)
        out("RENDERTRANSFORM ok=" .. tostring(okRT) .. " type=" .. type(rt))
        if okRT and type(rt) == "table" then
            for _, line in ipairs(devSummarizeTable("rt", rt, 0, 2)) do out(line) end
        end
        for _, meth in ipairs({ "GetRenderTransformAngle", "GetRenderOpacity" }) do
            local okM, mv = pcall(function() return w[meth](w) end)
            out(meth .. " ok=" .. tostring(okM) .. " val=" .. tostring(mv))
        end
        local okS, slot = pcall(function() return w.Slot end)
        out("SLOT ok=" .. tostring(okS) .. " value=" .. tostring(slot))
        if okS and slot then
            local okC, cls = pcall(function() return devToText(slot:GetClass():GetFName()) end)
            out("SLOT class=" .. tostring(cls))
            for _, key in ipairs({ "LayoutData", "Anchors", "Offsets", "Alignment", "Padding", "ZOrder", "bAutoSize", "Size", "HorizontalAlignment", "VerticalAlignment", "Row", "Column", "RowSpan", "ColumnSpan" }) do
                local okv, v = pcall(function() return slot[key] end)
                if okv and v ~= nil then
                    if type(v) == "table" then
                        out("SLOT." .. key .. ":")
                        for _, line in ipairs(devSummarizeTable("slot." .. key, v, 0, 2)) do out(line) end
                    else
                        out("SLOT." .. key .. " = " .. (type(v) == "userdata" and devObjName(v) or tostring(v)))
                    end
                end
            end
            for _, meth in ipairs({ "GetPosition", "GetSize", "GetLayout" }) do
                local okm, v = pcall(function() return slot[meth](slot) end)
                if okm and v ~= nil then
                    out("SLOT:" .. meth .. " = " .. (type(v) == "table" and "table" or tostring(v)))
                    if type(v) == "table" then
                        for _, line in ipairs(devSummarizeTable("ret", v, 0, 2)) do out(line) end
                    end
                end
            end
        end
        -- common visual properties
        for _, key in ipairs({ "WidgetStyle", "Brush", "ColorAndOpacity", "Font", "RenderOpacity", "RenderTransform", "bIsEnabled", "BackgroundColor", "ContentColorAndOpacity", "ButtonColorAndOpacity", "IsFocusable", "Visibility" }) do
            local okv, v = pcall(function() return w[key] end)
            if okv and v ~= nil then
                if key == "WidgetStyle" and type(v) == "table" then
                    out("WidgetStyle keys:")
                    local keys = {}
                    for k, _ in pairs(v) do keys[#keys + 1] = k end
                    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
                    for _, k in ipairs(keys) do
                        local bv = v[k]
                        if type(bv) == "table" then out("  " .. tostring(k) .. ": " .. devBrushSummary(bv))
                        elseif type(bv) == "userdata" then out("  " .. tostring(k) .. " = " .. devObjName(bv))
                        else out("  " .. tostring(k) .. " = " .. tostring(bv)) end
                    end
                elseif type(v) == "table" then
                    out(key .. ":")
                    local lines = devSummarizeTable(key, v, 0, 2)
                    for _, line in ipairs(lines) do out(line) end
                    if v.DrawAs ~= nil or v.ResourceObject ~= nil then out("  BRUSH " .. devBrushSummary(v)) end
                elseif type(v) == "userdata" then
                    out(key .. " = " .. devObjName(v))
                else
                    out(key .. " = " .. tostring(v))
                end
            end
        end
        -- user widget inner tree
        local okT, innerTree = pcall(function() return w.WidgetTree end)
        if okT and innerTree and innerTree.RootWidget then
            out("INNERTREE " .. devObjName(innerTree.RootWidget))
            local count = 0
            local function walk(wv, depth)
                if not valid(wv) or depth > 12 then return end
                count = count + 1
                out(devWidgetInfo(wv, count, "inner" .. depth))
                for _, key in ipairs({ "WidgetStyle", "Brush", "ColorAndOpacity", "RenderOpacity", "Font", "BackgroundColor", "ContentColorAndOpacity", "ButtonColorAndOpacity" }) do
                    local okv, v = pcall(function() return wv[key] end)
                    if okv and v ~= nil then
                        if key == "WidgetStyle" and type(v) == "table" then
                            local keys = {}
                            for k, _ in pairs(v) do keys[#keys + 1] = k end
                            table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
                            for _, k in ipairs(keys) do
                                local bv = v[k]
                                if type(bv) == "table" then out("    style." .. tostring(k) .. " = " .. devBrushSummary(bv))
                                elseif type(bv) == "userdata" then out("    style." .. tostring(k) .. " = " .. devObjName(bv))
                                else out("    style." .. tostring(k) .. " = " .. tostring(bv)) end
                            end
                        elseif type(v) == "table" then
                            if v.DrawAs ~= nil or v.ResourceObject ~= nil then
                                out("    " .. key .. " = " .. devBrushSummary(v))
                            else
                                local sub = {}
                                for k2, v2 in pairs(v) do
                                    if type(v2) == "number" or type(v2) == "boolean" or type(v2) == "string" then sub[#sub + 1] = tostring(k2) .. "=" .. tostring(v2) end
                                end
                                table.sort(sub)
                                out("    " .. key .. " = {" .. table.concat(sub, ",") .. "}")
                            end
                        elseif type(v) == "userdata" then
                            out("    " .. key .. " = " .. devObjName(v))
                        else
                            out("    " .. key .. " = " .. tostring(v))
                        end
                    end
                end
                local okCls, clsRaw = pcall(function() return wv:GetClass():GetFName() end)
                local clsName = okCls and devToText(clsRaw) or ""
                if clsName == "Button" then
                    local okw, ws = pcall(function() return wv.WidgetStyle end)
                    if okw and ws ~= nil then
                        out("    >>> ButtonStyle detail")
                        for _, state in ipairs({ "Normal", "Hovered", "Pressed", "Disabled" }) do
                            local okb, br = pcall(function() return ws[state] end)
                            if okb and br ~= nil then devBrushDetail(out, br, state) end
                        end
                        for _, k in ipairs({ "NormalPadding", "PressedPadding" }) do
                            local okp, pad = pcall(function() return ws[k] end)
                            if okp and pad ~= nil then
                                local vals = {}
                                for _, kk in ipairs({ "Left", "Top", "Right", "Bottom" }) do
                                    local okv, vv = pcall(function() return pad[kk] end)
                                    if okv and vv ~= nil then vals[#vals + 1] = kk .. "=" .. string.format("%.1f", vv) end
                                end
                                out("    " .. k .. " = {" .. table.concat(vals, ",") .. "}")
                            end
                        end
                    end
                    local okco, co = pcall(function() return wv.ColorAndOpacity end)
                    if okco and co ~= nil then out("    Button.ColorAndOpacity = " .. devColorStr(co)) end
                elseif clsName == "Image" then
                    local okb, br = pcall(function() return wv.Brush end)
                    if okb and br ~= nil then devBrushDetail(out, br, "ImageBrush") end
                    local okco, co = pcall(function() return wv.ColorAndOpacity end)
                    if okco and co ~= nil then out("    Image.ColorAndOpacity = " .. devColorStr(co)) end
                elseif clsName == "Border" then
                    local okb, br = pcall(function() return wv.Brush end)
                    if okb and br ~= nil then devBrushDetail(out, br, "BorderBrush") end
                    local okco, co = pcall(function() return wv.BackgroundColor end)
                    if okco and co ~= nil then out("    Border.BackgroundColor = " .. devColorStr(co)) end
                elseif clsName == "TextBlock" or clsName == "RichTextBlock" then
                    local okco, co = pcall(function() return wv.ColorAndOpacity end)
                    if okco and co ~= nil then out("    Text.ColorAndOpacity = " .. devColorStr(co)) end
                    local okf, font = pcall(function() return wv.Font end)
                    if okf and font ~= nil then
                        local fparts = {}
                        for _, k in ipairs({ "Size", "TypefaceFontName" }) do
                            local okv, vv = pcall(function() return font[k] end)
                            if okv and vv ~= nil then fparts[#fparts + 1] = k .. "=" .. tostring(vv) end
                        end
                        local okfo, fo = pcall(function() return font.FontObject end)
                        if okfo and fo ~= nil then fparts[#fparts + 1] = "FontObject=" .. devObjName(fo) end
                        out("    Text.Font = " .. table.concat(fparts, "; "))
                    end
                end
                local okc, cnt = pcall(function() return wv:GetChildrenCount() end)
                if okc and cnt and cnt > 0 then
                    for i = 0, cnt - 1 do
                        local okg, ch = pcall(function() return wv:GetChildAt(i) end)
                        if okg and valid(ch) then walk(ch, depth + 1) end
                    end
                end
            end
            walk(innerTree.RootWidget, 0)
            out("INNERCOUNT " .. count)
        else
            out("NO INNERTREE ok=" .. tostring(okT) .. " err=" .. tostring(innerTree))
        end
        f:close()
        devLog("wprobe %s wrote %s", name, outPath)
    end

    local function execDev(cmd)
        local op, arg = cmd:match("^(%S+)%s*(.-)$")
        if op == "status" then
            if not S then devLog("status no_session"); return end
            local snap = snapGrid(S)
            devLog("status puzzle=%s nodes=%d tree=%s active=%d stack=%d depth=%s board=%s file=%s",
                S.puzzleId, countNodes(S), devTreeString(S), S.active, #S.undoStack, tostring(nativeDepth(S)),
                snap and devBoardHash(snap) or "nil", tostring(S.path))
            local ops = {}
            for i, o in ipairs(S.undoStack) do ops[#ops + 1] = string.format("%s@%d", o.kind, o.depth) end
            local rows = buildTreeRows(S)
            local shown = {}
            for _, r in ipairs(rows) do
                if r.kind == "node" then shown[#shown + 1] = string.format("#%d=id%d", r.number, r.id) end
            end
            devLog("display=[%s]", table.concat(shown, ","))
            devLog("stack=[%s] lastReq=%d toast=%s", table.concat(ops, ","), S.lastRequests, tostring(V.toastText))
        elseif op == "uidump" then
            devDumpWidgets()
        elseif op == "wprobe" then
            devProbeWidget(arg)
        elseif op == "setvis" then
            local nm, vv = arg:match("^(%S+)%s+(%d+)$")
            if not nm then devLog("setvis usage: setvis Name 0|1|2|3|4"); return end
            local w = devFindWidget(nm)
            if not w and S and S.ui then
                local ok, direct = pcall(function() return S.ui[nm] end)
                if ok and valid(direct) then w = direct end
            end
            if valid(w) then
                w:SetVisibility(tonumber(vv))
                devLog("setvis %s -> %s", nm, vv)
            else
                devLog("setvis %s not found", nm)
            end
        elseif op == "btntest" then
            if not S or not V.root then devLog("btntest no session"); return end
            local outer = devFindWidget("UndoButton")
            if not outer then devLog("btntest UndoButton not found"); return end
            local srcBtn, srcLabel = nil, nil
            local function findIn(w, wantLabel)
                if not valid(w) then return end
                local okc, cls = pcall(function() return devToText(w:GetClass():GetFName()) end)
                local okn, nm = pcall(function() return devToText(w:GetFName()) end)
                if wantLabel then
                    if okc and cls == "TextBlock" and okn and nm == "LabelText" then srcLabel = w end
                else
                    if okc and cls == "Button" then srcBtn = w end
                end
                if srcBtn and srcLabel then return end
                local okcc, cnt = pcall(function() return w:GetChildrenCount() end)
                if okcc and cnt and cnt > 0 then
                    for i = 0, cnt - 1 do
                        local okg, ch = pcall(function() return w:GetChildAt(i) end)
                        if okg and valid(ch) then findIn(ch, wantLabel) end
                    end
                end
            end
            local it = outer.WidgetTree
            findIn(it.RootWidget, false)
            findIn(it.RootWidget, true)
            devLog("btntest srcBtn=%s srcLabel=%s", tostring(srcBtn), tostring(srcLabel))
            if not srcBtn then return end
            local style = srcBtn.WidgetStyle
            devLog("btntest style type=%s val=%s", type(style), tostring(style))
            local btn = newWidget("Button", V.tree)
            local ok, err = pcall(function() btn:SetStyle(style) end)
            devLog("btntest SetStyle ok=%s err=%s", tostring(ok), tostring(err))
            if not ok then
                local ok2, err2 = pcall(function() btn.WidgetStyle = style end)
                devLog("btntest assign Style ok=%s err=%s", tostring(ok2), tostring(err2))
            end
            local label = textLabel(V.tree, "保存存档点", 18, { R = 0.009, G = 0.009, B = 0.009, A = 1 }, 1)
            if srcLabel then
                local okf, errf = pcall(function() label:SetFont(srcLabel.Font) end)
                devLog("btntest SetFont ok=%s err=%s", tostring(okf), tostring(errf))
            end
            local okc, errc = pcall(function() btn:SetContent(label) end)
            devLog("btntest SetContent ok=%s err=%s", tostring(okc), tostring(errc))
            if not okc then
                local oka, erra = pcall(function() btn:AddChild(label) end)
                devLog("btntest AddChild ok=%s err=%s", tostring(oka), tostring(erra))
            end
            local okv, errv = pcall(function() canvasAdd(V.root, btn, 1691, 900, 190, 44, 120) end)
            devLog("btntest canvasAdd ok=%s err=%s", tostring(okv), tostring(errv))
            V.devTestButton = btn
        elseif op == "clicktool" then
            local n = tonumber(arg)
            if V.buttons[n] and valid(V.buttons[n].hit) then
                V.buttons[n].hit:SetIsChecked(true)
                devLog("clicktool %d queued", n)
            else devLog("clicktool %d missing", n) end
        elseif op == "clickpanel" then
            local kind, id = arg:match("^(%S+)%s*(%d*)$")
            id = tonumber(id)
            local found = false
            for _, item in ipairs(V.panelHits) do
                if item.kind == kind and (not id or item.nodeId == id) then
                    item.hit:SetIsChecked(true)
                    found = true
                    devLog("clickpanel %s %s queued", kind, tostring(id))
                    break
                end
            end
            if not found then devLog("clickpanel %s %s NOT FOUND", tostring(kind), tostring(id)) end
        elseif op == "snapshot" then
            if S then
                local snap = snapGrid(S)
                devLog("snapshot bytes=%d board=%s depth=%s", #(snap or ""), snap and devBoardHash(snap) or "nil", tostring(nativeDepth(S)))
            end
        elseif op == "mutate" then
            if S then devLog("mutate -> %s", tostring(native(string.format("mutate %x", S.gridAddr)))) end
        elseif op == "gameundo" then
            if S then devLog("gameundo -> %s", tostring(native(string.format("gameundo %x", S.gridAddr)))) end
        elseif op == "undo_direct" then
            if S then devLog("undo_direct -> %s", tostring(select(1, handleUndoRequest(S)))) end
        elseif op == "enter" then
            local cube, id = devFindCube(arg)
            if cube then
                local resp = native(string.format("enter %x", cube:GetAddress()))
                devLog("enter %s -> %s", id, tostring(resp))
            else devLog("enter target not found: %s", arg) end
        elseif op == "close" then
            if S and valid(S.ui) then
                local okc, errc = pcall(function() return S.ui:BP_Close() end)
                devLog("close ok=%s err=%s", tostring(okc), tostring(errc))
            else devLog("close: no session") end
        elseif op == "panelpage" then
            devLog("panel page=%s hits=%d open=%s", tostring(V.page), #V.panelHits, tostring(V.treeOpen))
        elseif op == "devpage" then
            V.page = math.max(1, tonumber(arg) or 1)
            V.panelDirty = true
            devLog("devpage -> %d", V.page)
        elseif op == "file" then
            if S then
                local f = io.open(S.path, "rb")
                devLog("file exists=%s size=%s", tostring(f ~= nil), f and tostring((f:seek("end"))) or "0")
                if f then f:close() end
            end
        elseif op == "reload" then
            if S then
                local T = { path = S.path, puzzleId = S.puzzleId, nodes = {}, nextId = 1, active = 0 }
                loadTree(T)
                devLog("reload nodes=%d tree=%s active=%d next=%d", countNodes(T), devTreeString(T), T.active, T.nextId)
            end
        else
            devLog("unknown dev command: %s", cmd)
        end
    end

    local function devTick()
        local now = os.clock()
        if now >= DEV.nextAt then
            DEV.nextAt = now + 0.7
            if DEV.stage == 0 then
                local mm = FindFirstOf("MainMenu")
                if not valid(mm) then mm = FindFirstOf("WBP_MainMenu_C") end
                if valid(mm) then
                    local ok = pcall(function() return mm[playFn](mm) end)
                    devLog("menu play ok=%s", tostring(ok))
                    DEV.stage = 1
                    DEV.nextAt = now + 2.5
                end
            elseif DEV.stage == 1 then
                local mm = FindFirstOf("MainMenu")
                if not valid(mm) then mm = FindFirstOf("WBP_MainMenu_C") end
                if valid(mm) then
                    local ok = pcall(function() return mm[slotFn](mm) end)
                    devLog("menu slot1 ok=%s", tostring(ok))
                end
                DEV.stage = 2
                DEV.nextAt = now + 7
            elseif DEV.stage == 2 then
                local pm = FindFirstOf("PuzzleManager")
                if valid(pm) and valid(pm.ActiveSaveData) then
                    local cube, id = devFindCube(DEV.targetSuffix)
                    if cube then
                        local resp = native(string.format("enter %x", cube:GetAddress()))
                        devLog("auto enter %s -> %s", id, tostring(resp))
                        DEV.stage = 3
                        DEV.nextAt = now + 4
                    else
                        devLog("waiting for target cube")
                    end
                else
                    devLog("waiting for save data")
                end
            elseif DEV.stage == 3 then
                if S then
                    devLog("auto session ready puzzle=%s nodes=%d active=%d", S.puzzleId, countNodes(S), S.active)
                    DEV.stage = 4
                else
                    devLog("waiting for session")
                end
            end
        end

        local f = io.open(bridgeDir .. "\\devcmd.txt", "rb")
        if f then
            local cmd = (f:read("*a") or ""):gsub("[\r\n]+", " "):gsub("^%s+", ""):gsub("%s+$", "")
            f:close()
            if cmd ~= "" then
                local wf = io.open(bridgeDir .. "\\devcmd.txt", "wb")
                if wf then wf:write(""); wf:close() end
                local ok, err = pcall(execDev, cmd)
                if not ok then devLog("execDev error: %s", tostring(err)) end
            end
        end
    end

    LoopInGameThreadWithDelay(120, function()
        local ok, err = pcall(devTick)
        if not ok then
            local now = os.clock()
            if not DEV.errAt or now - DEV.errAt > 2 then DEV.errAt = now; devLog("devTick error: %s", tostring(err)) end
        end
    end)
    devLog("harness ready")
end
