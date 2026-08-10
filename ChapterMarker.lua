-- "ChapterMarker.lua"

function descriptor()
    return {
        title = "ChapterMarker",
        version = "2.0.260810",
        author = "Lasse Saranto",
        url = 'http://',
        shortdesc = "ChapterMarker",
        description = "This extension allows you to easily set chapter points to any video while watching it in VLC, in either Matroska/OGM or FFmpeg metadata format. Any existing chapter files or embedded chapters are detected automatically and offered for import on opening. Chapter times and names can be edited directly in the list. The chapter file is saved next to the video file. You can then manually add the chapter file to the video file. NOTE: The chapter file is overwriten without checks or confirmation!",
        capabilities = {"input-listener"}
    }
end


-- Install
-- Windows: %APPDATA%/vlc/lua/extensions/ChapterMarker.lua
-- Mac:     /Applications/VLC/.../lua/extensions/ChapterMarker.lua
-- Linux:   ~/.local/share/vlc/lua/extensions/ChapterMarker.lua

-- Matroska/OGM chapter file format example:
-- CHAPTER01=00:00:00.000
-- CHAPTER01NAME=Intro
-- CHAPTER02=00:02:30.000
-- CHAPTER02NAME=Baby prepares to rock
-- CHAPTER03=00:02:42.300
-- CHAPTER03NAME=Baby rocks the house

-- FFmpeg metadata chapter file format example:
-- ;FFMETADATA1
-- [CHAPTER]
-- TIMEBASE=1/1000
-- START=0
-- END=150000
-- title=Intro
-- [CHAPTER]
-- TIMEBASE=1/1000
-- START=150000
-- END=162300
-- title=Baby prepares to rock

-- How to add chapters to a video file using ffmpeg:
-- MKV
-- ffmpeg -i input.mkv -i chapters.txt -map 0 -map_metadata 1 -c copy output.mkv

-- MP4 (FFmpeg metadata chapter file)
-- ffmpeg -i input.mp4 -i chapters.ffmeta.txt -map 0 -map_metadata 1 -map_chapters 1 -c copy output.mp4
-- NOTE: -map_chapters 1 is required if input.mp4 already has embedded
-- chapters -- without it, ffmpeg silently keeps the video's existing
-- chapters instead of using the ones from chapters.ffmeta.txt.


function activate()
    -- this is where extension starts
    -- VLC only allows one dialog per extension at a time, so we either land on
    -- the source picker (if try_auto_load opens one) or fall back to the editor.
    if not try_auto_load() then
        open_editor(FORMAT_MATROSKA)
    end
end

function deactivate()
    -- Also fires when VLC itself is closing (not just this dialog), so
    -- mirror close()'s guard here too. Note: if VLC tears extensions down
    -- without giving Lua a chance to open a new dialog and wait on it
    -- during full application shutdown, this can't block the quit --
    -- untested against that scenario.
    if not_saved and not warning_open then
        show_unsaved_warning()
    end
end

function close()
    -- function triggered on dialog box close event
    if not_saved then
        show_unsaved_warning()
    else
        vlc.deactivate()
    end
end

function input_changed()
    -- related to capabilities={"input-listener"} in descriptor()
    -- triggered by Start/Stop media input event
    local input = vlc.object.input()
    if not input then
        if not_saved and not warning_open then
            show_unsaved_warning()
        end
    else
        try_auto_load()
    end
end

-- Custom part, Dialog box example: -------------------------

newline = "\n" -- .. string.char(10)  .. string.char(13)
not_saved = false
warning_open = false
last_known_filename = nil -- last filename the code itself wrote into the field

FORMAT_MATROSKA = 1
FORMAT_FFMPEG = 2

chapters = {} -- ordered list of { time_ms = <number>, name = <string> }

-- VLC only allows a single open dialog per extension. `w` always refers to
-- whichever dialog is currently showing; every dialog-opening function must
-- go through close_current_dialog() first.
w = nil

function close_current_dialog()
    if w then
        pcall(function() w:delete() end)
        w = nil
    end
end

function open_editor(default_format)
    default_format = default_format or FORMAT_MATROSKA
    close_current_dialog()
    w = vlc.dialog("ChapterMarker")
    -- Widgets are added in visual layout order: row by row, left to right.
    -- Quitting VLC itself doesn't reliably give this extension a chance to
    -- block the exit and warn about unsaved chapters, so keep a permanent
    -- reminder visible instead of relying solely on that guard.
    lbl_quit_warning = w:add_label(
        "<span style=\"font-size:14px\"><strong><div style=\"color:black\">Warning: Unsaved edits are lost if VLC is closed or auto-closes!</div></strong></span>",
        1, 1, 5, 1)
    -- Invisible width spacer: a monospace <pre> block of spaces on its own
    -- row, spanning the full width -- the same spacer trick the original
    -- template used (lbl_d11).
    -- spacer_lbl = w:add_label("<pre>" .. string.rep(" ", 90) .. "</pre>", 1, 2, 5, 1)
    file_content = w:add_list(1, 3, 5, 1)
    -- Invisible height spacer: placed as an extra narrow column *inside the
    -- list's own row* (not its own row) so the forced height lands on the
    -- list's row specifically, instead of leaving a dead gap elsewhere.
    vspacer_lbl = w:add_label("<pre>" .. string.rep("\n", 20) .. "</pre>", 6, 3, 1, 1)
    btn_addChapter = w:add_button("Add chapter", add_chapter, 1, 4, 1, 1)
    lbl_notsaved = w:add_label("", 3, 4, 1, 1)
    btn_edit = w:add_button("Edit", click_edit_line, 5, 4, 1, 1)
    -- Format only controls what Save writes now (the list shows plain
    -- time -- name regardless of format), so it lives right above the
    -- filename/Save row instead of at the top.
    lbl_format = w:add_label("Format:", 1, 5, 1, 1)
    dd_format = w:add_dropdown(1, 6, 4, 1)
    if default_format == FORMAT_FFMPEG then
        dd_format:add_value("FFmpeg metadata", FORMAT_FFMPEG)
        dd_format:add_value("Matroska/OGM (.txt)", FORMAT_MATROSKA)
    else
        dd_format:add_value("Matroska/OGM (.txt)", FORMAT_MATROSKA)
        dd_format:add_value("FFmpeg metadata", FORMAT_FFMPEG)
    end
    btn_default_filename = w:add_button("Default filename", click_default_filename, 5, 6, 1, 1)
    lbl_filename = w:add_label("Filename:", 1, 7, 1, 1)
    tinput_filename = w:add_text_input("", 1, 8, 4, 1)
    btn_save = w:add_button("Save", click_save, 5, 8, 1, 1)
    render_display()
    -- lbl_notsaved is always freshly created empty above; sync it with the
    -- real not_saved state here so callers can't forget to (this was the
    -- cause of the indicator going stale/blank after some paths, e.g.
    -- cancelling an edit).
    update_saved()
end

function update_saved()
    if not_saved then
        lbl_notsaved:set_text("<span style=\"font-size:14px\"><strong><div style=\"color:red\">Not saved</div></strong></span>")
        else
        lbl_notsaved:set_text("")
    end
end

function show_unsaved_warning()
    if warning_open then return end
    warning_open = true
    -- Snapshot what click_save() needs before the editor dialog (and its
    -- widgets) gets deleted by close_current_dialog().
    pending_save_filename = tinput_filename and tinput_filename:get_text() or nil
    pending_save_format = dd_format and dd_format:get_value() or FORMAT_MATROSKA
    close_current_dialog()
    w = vlc.dialog("Unsaved Chapters")
    w:add_label("You have unsaved chapters. Save before closing?", 1, 1, 2, 1)
    w:add_button("Save", warning_save, 1, 2)
    w:add_button("Discard", warning_discard, 2, 2)
end

function warning_save()
    write_chapters_to_file(pending_save_filename, pending_save_format)
    not_saved = false
    warning_open = false
    close_current_dialog()
    vlc.deactivate()
end

function warning_discard()
    not_saved = false
    warning_open = false
    close_current_dialog()
    vlc.deactivate()
end


-- Time helpers -----------------------------------------------------

function ms_to_timestring(time_ms)
    local milliseconds = math.floor(time_ms%1000)
    local seconds = (math.floor(time_ms/1000)%60)
    local minutes = (math.floor(time_ms/1000/60)%60)
    local hours = math.floor(time_ms/1000/60/60)
    return string.format("%02d:%02d:%02d.%03d",hours,minutes,seconds,milliseconds)
end

-- Same as ms_to_timestring but with an unpadded hour, for default chapter
-- names ("Chapter h:mm:ss.mmm") -- readable without the CHAPTERxx-style
-- sequence number, which would go stale/misleading once chapters can be
-- reordered by time.
function ms_to_short_timestring(time_ms)
    local milliseconds = math.floor(time_ms%1000)
    local seconds = (math.floor(time_ms/1000)%60)
    local minutes = (math.floor(time_ms/1000/60)%60)
    local hours = math.floor(time_ms/1000/60/60)
    return string.format("%d:%02d:%02d.%03d",hours,minutes,seconds,milliseconds)
end

function time_to_ms(timestring)
    local h,m,s,ms = string.match(timestring, "(%d+):(%d+):(%d+)%.(%d+)")
    if not h then return 0 end
    return (tonumber(h)*3600 + tonumber(m)*60 + tonumber(s))*1000 + tonumber(ms)
end

function is_valid_timestring(timestring)
    return string.match(timestring, "^%d+:%d+:%d+%.%d+$") ~= nil
end

-- Stable sort by time_ms (ties keep their original relative order), used
-- after an edit changes a chapter's time so playback/CHAPTER numbering and
-- FFmpeg's derived END= values stay chronologically consistent.
function sort_chapters_by_time()
    local indexed = {}
    for i, ch in ipairs(chapters) do
        indexed[i] = { ch = ch, orig = i }
    end
    table.sort(indexed, function(a, b)
        if a.ch.time_ms == b.ch.time_ms then
            return a.orig < b.orig
        end
        return a.ch.time_ms < b.ch.time_ms
    end)
    local sorted = {}
    for i, entry in ipairs(indexed) do
        sorted[i] = entry.ch
    end
    chapters = sorted
end


-- Format rendering / parsing -----------------------------------------

-- Both formatters return a plain array of lines (no separator baked in).
-- They're only used at Save time now -- the on-screen list shows a plain
-- "time -- name" summary regardless of format (see render_display()).
function format_matroska(chapter_list)
    local parts = {}
    for i, ch in ipairs(chapter_list) do
        local idx = string.format("%02d", i)
        table.insert(parts, string.format("CHAPTER%s=%s", idx, ms_to_timestring(ch.time_ms)))
        table.insert(parts, string.format("CHAPTER%sNAME=%s", idx, ch.name))
    end
    return parts
end

function format_ffmpeg(chapter_list)
    local parts = { ";FFMETADATA1" }
    for i, ch in ipairs(chapter_list) do
        local start_ms = ch.time_ms
        local end_ms
        if chapter_list[i+1] then
            end_ms = chapter_list[i+1].time_ms
        else
            end_ms = start_ms + 1
        end
        table.insert(parts, "[CHAPTER]")
        table.insert(parts, "TIMEBASE=1/1000")
        table.insert(parts, "START=" .. start_ms)
        table.insert(parts, "END=" .. end_ms)
        table.insert(parts, "title=" .. ch.name)
    end
    return parts
end

function parse_matroska(text)
    local times = {}
    local names = {}
    for line in string.gmatch(text, "[^\r\n]+") do
        local num, ts = string.match(line, "^CHAPTER(%d+)=(.+)$")
        if num then
            times[tonumber(num)] = ts
        else
            local num2, nm = string.match(line, "^CHAPTER(%d+)NAME=(.*)$")
            if num2 then
                names[tonumber(num2)] = nm
            end
        end
    end
    local nums = {}
    for k in pairs(times) do table.insert(nums, k) end
    table.sort(nums)
    local result = {}
    for _, num in ipairs(nums) do
        table.insert(result, { time_ms = time_to_ms(times[num]), name = names[num] or ("Chapter " .. num) })
    end
    return result
end

function parse_ffmeta(text)
    local result = {}
    local in_chapter = false
    local cur_start, cur_title

    local function flush()
        if in_chapter and cur_start then
            table.insert(result, { time_ms = cur_start, name = cur_title or ("Chapter " .. (#result+1)) })
        end
    end

    for line in string.gmatch(text, "[^\r\n]+") do
        if line == "[CHAPTER]" then
            flush()
            in_chapter = true
            cur_start = nil
            cur_title = nil
        elseif in_chapter then
            local s = string.match(line, "^START=(%d+)$")
            if s then cur_start = tonumber(s) end
            local t = string.match(line, "^title=(.*)$")
            if t then cur_title = t end
        end
    end
    flush()
    return result
end

function render_display()
    -- Plain "time -- name" summary, independent of the save format -- each
    -- list row id is simply the chapter's index, so editing/selection maps
    -- straight back to chapters[id] with no extra lookup table needed.
    file_content:clear()
    for i, ch in ipairs(chapters) do
        file_content:add_value(ms_to_timestring(ch.time_ms) .. " -- " .. ch.name, i)
    end
end


-- Filename helpers ---------------------------------------------------

function format_suffix()
    if dd_format:get_value() == FORMAT_FFMPEG then
        return ".ffmeta.txt"
    else
        return ".chapters.txt"
    end
end

function auto_filename_for_current_video()
    local item = vlc.input.item()
    if not item then return nil end
    local path = vlc.strings.make_path(item:uri())
    if not path then return nil end
    return path .. format_suffix()
end

function ensure_filename_autofill()
    local current = tinput_filename:get_text()
    if #current <= 0 then
        local auto = auto_filename_for_current_video()
        if auto then
            tinput_filename:set_text(auto)
            last_known_filename = auto
        end
    end
end

function click_default_filename()
    -- Unconditionally resets the filename to the default for the current
    -- video + selected format, overwriting anything already typed there.
    local auto = auto_filename_for_current_video()
    if auto then
        tinput_filename:set_text(auto)
        last_known_filename = auto
    end
end


-- File I/O -------------------------------------------------------------

function file_exists(path)
    local f = vlc.io.open(path, "r")
    if f then
        f:close()
        return true
    end
    return false
end

function read_file(path)
    local f = vlc.io.open(path, "r")
    if not f then return nil end
    local content = f:read("*a")
    f:close()
    return content
end

function write_chapters_to_file(filename, format)
    if not filename or #filename <= 0 then return false end
    local lines
    if format == FORMAT_FFMPEG then
        lines = format_ffmpeg(chapters)
    else
        lines = format_matroska(chapters)
    end
    local content = table.concat(lines, newline)
    local file = vlc.io.open(filename,"w")
    if not file then return false end
    file:write(content)
    file:flush()
    file:close()
    return true
end

function click_save()
    local output_filename = tinput_filename:get_text()
    local format = dd_format:get_value()
    if write_chapters_to_file(output_filename, format) then
        not_saved = false
        -- Explicit positive feedback instead of update_saved()'s silent
        -- blank -- otherwise a successful Save gave no visible confirmation
        -- at all. This is a one-off message for this click; it doesn't
        -- persist across the next open_editor(), which shows blank again
        -- via update_saved().
        lbl_notsaved:set_text("<span style=\"font-size:14px\"><strong><div style=\"color:green\">Saved</div></strong></span>")
    else
        lbl_notsaved:set_text("<span style=\"font-size:14px\"><strong><div style=\"color:red\">Save failed</div></strong></span>")
    end
end

function add_chapter()
    local input = vlc.object.input()
    if input then
        local var_time = vlc.var.get(input,"time")
        local time_ms = math.floor(var_time/1000)

        table.insert(chapters, { time_ms = time_ms, name = "Chapter " .. ms_to_short_timestring(time_ms) })
        -- Keep the list chronological even when adding a chapter earlier
        -- than the last one already there (e.g. after seeking backward).
        sort_chapters_by_time()

        render_display()
        ensure_filename_autofill()

        not_saved = true
        update_saved()
    end
end

-- Edit a chapter's time and name together --------------------------------

function click_edit_line()
    local selection = file_content:get_selection()
    if not selection then return end
    local id
    for k in pairs(selection) do id = k; break end
    if not id or not chapters[id] then return end
    -- The edit dialog can sit open for a while; pause so the video doesn't
    -- run to the end (and possibly close VLC) while it's up.
    if vlc.playlist.status() == "playing" then
        vlc.playlist.pause()
    end
    show_edit_dialog(id)
end

function show_edit_dialog(chapter_index)
    pending_edit_chapter = chapter_index
    pending_format_after_edit = dd_format and dd_format:get_value() or FORMAT_MATROSKA
    pending_filename_after_edit = tinput_filename and tinput_filename:get_text() or nil
    close_current_dialog()
    w = vlc.dialog("Edit Chapter")
    w:add_label("Time (HH:MM:SS.mmm)", 1, 1, 3, 1)
    edit_time_input = w:add_text_input(ms_to_timestring(chapters[chapter_index].time_ms), 1, 2, 3, 1)
    w:add_label("Name", 1, 3, 3, 1)
    edit_name_input = w:add_text_input(chapters[chapter_index].name, 1, 4, 3, 1)
    edit_error_lbl = w:add_label("", 1, 5, 3, 1)
    -- Delete gets its own row, separate from Cancel/OK, so it's not next to
    -- them where a misclick could delete a chapter instead of cancelling.
    w:add_button("Delete", click_delete_chapter, 1, 6, 1, 1)
    w:add_label("", 1, 7, 1, 1)
    w:add_button("Cancel", click_cancel_edit, 2, 7, 1, 1)
    w:add_button("OK", click_confirm_edit, 3, 7, 1, 1)
end

function click_cancel_edit()
    open_editor(pending_format_after_edit)
    if pending_filename_after_edit then
        tinput_filename:set_text(pending_filename_after_edit)
    end
end

function click_confirm_edit()
    local time_value = edit_time_input:get_text()
    if not is_valid_timestring(time_value) then
        edit_error_lbl:set_text("<span style=\"color:red\">Invalid time -- expected HH:MM:SS.mmm</span>")
        return
    end
    chapters[pending_edit_chapter].time_ms = time_to_ms(time_value)
    chapters[pending_edit_chapter].name = edit_name_input:get_text()
    sort_chapters_by_time()
    open_editor(pending_format_after_edit)
    if pending_filename_after_edit then
        tinput_filename:set_text(pending_filename_after_edit)
    end
    not_saved = true
    update_saved()
end

function click_delete_chapter()
    table.remove(chapters, pending_edit_chapter)
    open_editor(pending_format_after_edit)
    if pending_filename_after_edit then
        tinput_filename:set_text(pending_filename_after_edit)
    end
    not_saved = true
    update_saved()
end


-- Auto-load existing chapter file / import embedded chapters -----------

function embedded_chapter_count(input)
    local list = vlc.var.get_list(input, "chapter")
    if type(list) ~= "table" then return 0 end
    return #list
end

function import_embedded_chapters(input)
    local list, names = vlc.var.get_list(input, "chapter")
    if type(list) ~= "table" then return {} end
    local original_chapter = vlc.var.get(input, "chapter")
    local original_time = vlc.var.get(input, "time")
    local imported = {}
    for i, id in ipairs(list) do
        vlc.var.set(input, "chapter", id)
        local t = vlc.var.get(input, "time")
        table.insert(imported, { time_ms = math.floor(t/1000), name = names[i] })
    end
    vlc.var.set(input, "chapter", original_chapter)
    vlc.var.set(input, "time", original_time)
    return imported
end

-- Returns true if it opened a dialog (source picker) that the caller should
-- treat as having taken over the single-dialog slot; false if there was
-- nothing to offer (caller decides what, if anything, to show instead).
function try_auto_load()
    if #chapters > 0 then
        vlc.msg.info("ChapterMarker: skip detection, chapters already loaded (" .. #chapters .. ")")
        return false
    end
    local input = vlc.object.input()
    if not input then
        vlc.msg.info("ChapterMarker: skip detection, vlc.object.input() is nil")
        return false
    end
    local item = vlc.input.item()
    if not item then
        vlc.msg.info("ChapterMarker: skip detection, vlc.input.item() is nil")
        return false
    end
    local uri = item:uri()
    local path = vlc.strings.make_path(uri)
    vlc.msg.info("ChapterMarker: uri=[" .. tostring(uri) .. "] path=[" .. tostring(path) .. "]")
    if not path then
        vlc.msg.info("ChapterMarker: skip detection, make_path returned nil")
        return false
    end

    local sources = {}
    local matroska_path = path .. ".chapters.txt"
    local ffmeta_path = path .. ".ffmeta.txt"
    vlc.msg.info("ChapterMarker: checking matroska_path=[" .. matroska_path .. "] exists=" .. tostring(file_exists(matroska_path)))
    vlc.msg.info("ChapterMarker: checking ffmeta_path=[" .. ffmeta_path .. "] exists=" .. tostring(file_exists(ffmeta_path)))
    if file_exists(matroska_path) then
        table.insert(sources, { kind = "file", format = FORMAT_MATROSKA, path = matroska_path,
            label = "Matroska/OGM file: " .. matroska_path })
    end
    if file_exists(ffmeta_path) then
        table.insert(sources, { kind = "file", format = FORMAT_FFMPEG, path = ffmeta_path,
            label = "FFmpeg metadata file: " .. ffmeta_path })
    end
    local embedded_count = embedded_chapter_count(input)
    vlc.msg.info("ChapterMarker: embedded_count=" .. tostring(embedded_count))
    if embedded_count > 0 then
        table.insert(sources, { kind = "embedded",
            label = "Embedded chapters (" .. embedded_count .. " chapters)" })
    end

    vlc.msg.info("ChapterMarker: #sources=" .. #sources)
    if #sources > 0 then
        show_source_picker(sources)
        return true
    end
    return false
end

function show_source_picker(sources)
    close_current_dialog()
    w = vlc.dialog("Load Chapters")
    w:add_label("Existing chapters were found for this video. Choose one to load:", 1, 1, 2, 1)
    for i, src in ipairs(sources) do
        w:add_button(src.label, function() click_load_specific_source(src) end, 1, i + 1, 2, 1)
    end
    w:add_button("Start new", click_start_new, 1, #sources + 2, 2, 1)
end

function click_start_new()
    open_editor(FORMAT_MATROSKA)
end

function click_load_specific_source(src)
    if src.kind == "file" then
        load_chapters_from_file(src)
    elseif src.kind == "embedded" then
        show_embedded_import_confirm()
    end
end

function load_chapters_from_file(src)
    local content = read_file(src.path)
    if not content then
        open_editor(FORMAT_MATROSKA)
        return
    end

    if src.format == FORMAT_FFMPEG then
        chapters = parse_ffmeta(content)
    else
        chapters = parse_matroska(content)
    end

    -- open_editor() rebuilds the dialog so the format dropdown defaults to
    -- the loaded format (VLC's dropdown widget has no setter once created).
    open_editor(src.format)
    tinput_filename:set_text(src.path)
    last_known_filename = src.path
    not_saved = false
    update_saved()
end

function show_embedded_import_confirm()
    local input = vlc.object.input()
    if not input then
        open_editor(FORMAT_MATROSKA)
        return
    end
    local count = embedded_chapter_count(input)
    close_current_dialog()
    w = vlc.dialog("Import Embedded Chapters")
    w:add_label("Import " .. count .. " embedded chapters? Playback will briefly seek through the video.", 1, 1, 2, 1)
    w:add_button("Import", click_confirm_embedded_import, 1, 2)
    w:add_button("Cancel", click_cancel_embedded_import, 2, 2)
end

function click_cancel_embedded_import()
    open_editor(FORMAT_MATROSKA)
end

function click_confirm_embedded_import()
    local input = vlc.object.input()
    if not input then
        open_editor(FORMAT_MATROSKA)
        return
    end

    chapters = import_embedded_chapters(input)

    open_editor(FORMAT_MATROSKA)
    ensure_filename_autofill()

    not_saved = true
    update_saved()
end
