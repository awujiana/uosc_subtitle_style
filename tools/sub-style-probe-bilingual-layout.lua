-- sub-style-probe-bilingual-layout.lua —— v1.0.18 单轨双语 Style 排版真机探针
--
-- 由 sub-style-e2e.py 5o 组运行，分两轮（SUBSTYLE_BL_MODE 环境变量选择）：
--   layout（默认，无预置状态）：重载对照。夹具 Dial-CN 78/MarginV50、
--     Dial-JP 80/MarginV10（故意让 JP > CN×0.8），脚本应写：
--       Dial-JP.Fontsize=62.4 / Dial-JP.MarginV=10 / Dial-CN.MarginV=92
--     基线帧剔除托管键，排版帧为重载后解码器带着覆盖 init 的渲染。
--     ⚠ 本机 mpv 实证：按 Style 的 Fontsize 只在解码器 init 时生效，
--       会话中途改写列表只对 MarginV / FontName 生效（exp-fontsize 实验），
--       因此布局像素判据必须走重载轮。
--   font（E2E 预置 state 字体）：只验属性——竖排(@)字体保向
--     （Vert-CN.FontName=@Noto Sans CJK SC）、Dial-CN.FontName 无 @、
--     无全局 FontName=（全局 FontName 会把 @ 样式压成横排）。
--
-- 探针自行 quit，不要在生产配置常驻加载。

local SETTLE = 1.2
local PREFIX = 'script-message-to uosc_subtitle_style '
local MODE = (os.getenv('SUBSTYLE_BL_MODE') or 'layout'):lower()

local pass, fail = 0, 0
local failures = {}
local ctx_original = nil

local function record(name, ok, detail)
    if ok then pass = pass + 1 else
        fail = fail + 1
        failures[#failures + 1] = name
    end
    print(string.format('PROBE %s %s%s', ok and 'PASS' or 'FAIL', name,
        detail and (' | ' .. tostring(detail)) or ''))
end

local function after(sec, fn) mp.add_timeout(sec, fn) end
local function cmd(c) mp.command(PREFIX .. c) end

local function override_value(key)
    for _, entry in ipairs(mp.get_property_native('sub-ass-style-overrides') or {}) do
        local value = entry:match('^%s*' .. key:gsub('%-', '%%-') .. '%s*=(.+)$')
        if value then return tonumber(value) or value end
    end
    return nil
end

local function override_raw(key)
    for _, entry in ipairs(mp.get_property_native('sub-ass-style-overrides') or {}) do
        local value = entry:match('^%s*' .. key:gsub('%-', '%%-') .. '%s*=(.+)$')
        if value then return value end
    end
    return nil
end

local function has_global_fontname()
    for _, entry in ipairs(mp.get_property_native('sub-ass-style-overrides') or {}) do
        if entry:match('^%s*FontName%s*=') then return true end
    end
    return false
end

local function stats(tag)
    local ok1, subtitles = pcall(mp.command_native, {'screenshot-raw', 'subtitles'})
    local ok2, video = pcall(mp.command_native, {'screenshot-raw', 'video'})
    if not (ok1 and ok2) or type(subtitles) ~= 'table' or type(video) ~= 'table'
        or not subtitles.data or not video.data
        or subtitles.w ~= video.w or subtitles.h ~= video.h then
        print('BL ' .. tag .. ' NO_FRAME')
        return nil
    end
    local w, h = subtitles.w, subtitles.h
    local sa, sb = subtitles.stride, video.stride
    local da, db = subtitles.data, video.data
    local rows = {}
    local count = 0
    for y = 0, h - 1 do
        local row_count = 0
        for x = 0, w - 1 do
            local i, j = y * sa + x * 4 + 1, y * sb + x * 4 + 1
            local bb, gg, rr = da:byte(i, i + 2)
            local b2, g2, r2 = db:byte(j, j + 2)
            if math.abs(bb - b2) + math.abs(gg - g2) + math.abs(rr - r2) > 60 then
                row_count = row_count + 1
            end
        end
        rows[y] = row_count
        count = count + row_count
    end
    local occupied = {}
    for y, n in pairs(rows) do if n >= 2 then occupied[#occupied + 1] = y end end
    table.sort(occupied)
    local bands = {}
    for _, y in ipairs(occupied) do
        local band = bands[#bands]
        if not band or y > band.y1 + 2 then
            bands[#bands + 1] = {y0 = y, y1 = y}
        else
            band.y1 = y
        end
    end
    local result = {tag = tag, w = w, h = h, count = count, rows = rows, bands = bands}
    local descriptions = {}
    for i, band in ipairs(bands) do
        descriptions[i] = string.format('%d..%d', band.y0, band.y1)
    end
    print(string.format('BL %-10s n=%d bands=[%s] CN.MarginV=%s JP.Fontsize=%s',
        tag, count, table.concat(descriptions, ','),
        tostring(override_value('Dial-CN.MarginV')),
        tostring(override_value('Dial-JP.Fontsize'))))
    return result
end

local function band_count(s, y0, y1)
    local n = 0
    for y = y0, y1 do n = n + (s.rows[y] or 0) end
    return n
end

local function finish()
    print(string.format('PROBE SUMMARY pass=%d fail=%d %s', pass, fail,
        fail == 0 and 'ALL_OK' or ('FAILED: ' .. table.concat(failures, ','))))
    mp.commandv('quit')
end

----------------------------------------------------------------
-- font 模式：预置 state 字体，只验字体作用域属性。
----------------------------------------------------------------
local function run_font_mode()
    record('bl-vertical-font-kept',
        override_raw('Vert-CN.FontName') == '@Noto Sans CJK SC',
        tostring(override_raw('Vert-CN.FontName')))
    record('bl-cn-font-plain',
        override_raw('Dial-CN.FontName') == 'Noto Sans CJK SC',
        tostring(override_raw('Dial-CN.FontName')))
    record('bl-no-global-fontname', not has_global_fontname(),
        tostring(has_global_fontname()))
    finish()
end

----------------------------------------------------------------
-- layout 模式：无状态，重载对照像素判据。
----------------------------------------------------------------
local function check_layout(original, arranged)
    record('bl-cn-margin-override',
        math.abs((override_value('Dial-CN.MarginV') or 0) - 92) < 0.1,
        tostring(override_value('Dial-CN.MarginV')))
    record('bl-jp-margin-override',
        math.abs((override_value('Dial-JP.MarginV') or 0) - 10) < 0.1,
        tostring(override_value('Dial-JP.MarginV')))
    record('bl-jp-fontsize-override',
        math.abs((override_value('Dial-JP.Fontsize') or 0) - 62.4) < 0.01,
        tostring(override_value('Dial-JP.Fontsize')))
    record('bl-no-global-fontsize', override_value('Fontsize') == nil,
        tostring(override_value('Fontsize')))
    record('bl-no-global-playres', override_value('PlayResY') == nil,
        tostring(override_value('PlayResY')))
    if not original or not arranged then
        record('bl-frames-available', false, 'missing screenshot')
        finish()
        return
    end
    record('bl-original-two-language-lines-visible',
        original.count > 500 and #original.bands >= 1,
        string.format('n=%d bands=%d', original.count, #original.bands))
    local top = arranged.bands[1]
    local bottom = arranged.bands[#arranged.bands]
    record('bl-arranged-two-separated-bands',
        #arranged.bands >= 2 and top and bottom
        and top.y1 + 4 < bottom.y0,
        string.format('bands=%d first=%s last=%s', #arranged.bands,
            top and string.format('%d..%d', top.y0, top.y1) or 'nil',
            bottom and string.format('%d..%d', bottom.y0, bottom.y1) or 'nil'))
    record('bl-chinese-above-japanese',
        top.y0 < bottom.y0 and top.y1 < bottom.y0
        and band_count(arranged, 0, top.y1) > 100,
        string.format('top=%d..%d bottom=%d..%d',
            top.y0, top.y1, bottom.y0, bottom.y1))
    record('bl-japanese-remains-bottom',
        band_count(arranged, math.floor(arranged.h * 0.91), arranged.h - 1) > 100,
        tostring(band_count(arranged, math.floor(arranged.h * 0.91), arranged.h - 1)))
    record('bl-japanese-shrinks',
        arranged.count < original.count * 0.9,
        string.format('original=%d arranged=%d', original.count, arranged.count))
    finish()
end

local loaded_files = 0
mp.register_event('file-loaded', function()
    if MODE == 'font' then
        after(4.5, run_font_mode)
        return
    end
    loaded_files = loaded_files + 1
    if loaded_files > 2 then return end
    after(4.5, function()
        if loaded_files == 2 then
            check_layout(ctx_original, stats('arranged'))
            return
        end
        -- 临时移除脚本托管的定向项，取得原始排版基线；不调用 reset，
        -- 以免改变用户状态或触发黑边 / 字号等无关通道。
        local kept = {}
        for _, entry in ipairs(mp.get_property_native('sub-ass-style-overrides') or {}) do
            if not entry:match('^Dial%-[CNJP]+%.') then kept[#kept + 1] = entry end
        end
        mp.set_property_native('sub-ass-style-overrides', kept)
        mp.commandv('show-text', ' ', 60)
        after(SETTLE, function()
            ctx_original = stats('original')
            -- 同文件重新加载：按 Style 的 Fontsize 只在解码器 init 时生效，
            -- 必须让主脚本在 file-loaded 写好覆盖后随新解码器一起 init。
            mp.commandv('loadfile', mp.get_property('path'))
        end)
    end)
end)
