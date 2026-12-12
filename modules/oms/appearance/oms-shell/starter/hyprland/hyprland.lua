-- Written by OmShell so the Oms shell starts with Hyprland the first time.
-- The shell replaces this file with its own generated configuration as soon
-- as it runs; until then it also gives you a terminal (Super+Enter) and closes
-- windows (Super+Q).
hl.on("hyprland.start", function()
    hl.exec_cmd("oms")
end)
hl.bind("SUPER + RETURN", hl.dsp.exec_cmd("oms-terminal"))
hl.bind("SUPER + Q", hl.dsp.window.close())
