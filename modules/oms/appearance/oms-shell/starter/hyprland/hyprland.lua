-- Written by OmShell so the Oms shell starts with Hyprland the first time.
-- The shell replaces this file with its own generated configuration as soon
-- as it runs; until then it also gives you a terminal (SUPER+Q).
hl.on("hyprland.start", function()
    hl.exec_cmd("oms")
end)
hl.bind("SUPER + Q", hl.dsp.exec_cmd("kitty"))
