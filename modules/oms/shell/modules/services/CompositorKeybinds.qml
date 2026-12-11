import QtQuick
import Quickshell.Io
import qs.config
import qs.modules.globals
import "../../config/KeybindActions.js" as KeybindActions

QtObject {
    id: root

    property Process compositorProcess: Process {}

    property var previousOmsBinds: ({})
    property var previousCustomBinds: []
    property bool hasPreviousBinds: false

    property Timer applyTimer: Timer {
        interval: 100
        repeat: false
        onTriggered: applyKeybindsInternal()
    }

    function applyKeybinds() {
        applyTimer.restart();
    }

    // Helper function to check if an action is compatible with the current layout
    function isActionCompatibleWithLayout(action) {
        // If no layouts specified or empty array, action works in all layouts
        if (!action.layouts || action.layouts.length === 0)
            return true;

        // Check if current layout is in the allowed list
        const currentLayout = GlobalStates.compositorLayout;
        return action.layouts.indexOf(currentLayout) !== -1;
    }

    function cloneKeybind(keybind) {
        return {
            modifiers: keybind.modifiers ? keybind.modifiers.slice() : [],
            key: keybind.key || ""
        };
    }

    function storePreviousBinds() {
        if (!Config.keybindsLoader.loaded)
            return;

        const oms = Config.keybindsLoader.adapter.oms;

        // Store oms core keybinds
        previousOmsBinds = {
            oms: {
                launcher: cloneKeybind(oms.launcher),
                dashboard: cloneKeybind(oms.dashboard),
                assistant: cloneKeybind(oms.assistant),
                clipboard: cloneKeybind(oms.clipboard),
                emoji: cloneKeybind(oms.emoji),
                notes: cloneKeybind(oms.notes),
                tmux: cloneKeybind(oms.tmux),
                wallpapers: cloneKeybind(oms.wallpapers)
            },
            system: {
                overview: cloneKeybind(oms.system.overview),
                powermenu: cloneKeybind(oms.system.powermenu),
                config: cloneKeybind(oms.system.config),
                lockscreen: cloneKeybind(oms.system.lockscreen),
                tools: cloneKeybind(oms.system.tools),
                screenshot: cloneKeybind(oms.system.screenshot),
                screenrecord: cloneKeybind(oms.system.screenrecord),
                lens: cloneKeybind(oms.system.lens),
                reload: oms.system.reload ? cloneKeybind(oms.system.reload) : null,
                quit: oms.system.quit ? cloneKeybind(oms.system.quit) : null
            }
        };

        // Store custom keybinds
        const customBinds = Config.keybindsLoader.adapter.custom;
        previousCustomBinds = [];
        if (customBinds && customBinds.length > 0) {
            for (let i = 0; i < customBinds.length; i++) {
                const bind = customBinds[i];
                if (bind.keys) {
                    let keys = [];
                    for (let k = 0; k < bind.keys.length; k++) {
                        keys.push(cloneKeybind(bind.keys[k]));
                    }
                    previousCustomBinds.push({
                        keys: keys
                    });
                } else {
                    previousCustomBinds.push(cloneKeybind(bind));
                }
            }
        }

        hasPreviousBinds = true;
    }

    // Build an unbind target object (modifiers + key only).
    function makeUnbindTarget(keybind) {
        return {
            modifiers: keybind.modifiers || [],
            key: keybind.key || ""
        };
    }

    // Build a structured bind object from a core keybind (has all fields inline).
    function resolveBindAction(action, fallback) {
        const resolved = KeybindActions.resolveAction(action || fallback);
        if (!resolved) return null;
        return {
            dispatcher: resolved.dispatcher || "",
            argument: resolved.argument || "",
            flags: resolved.flags || ""
        };
    }

    function makeBindFromCore(keybind) {
        const resolved = resolveBindAction(keybind.action, keybind);
        if (!resolved) return null;
        return {
            modifiers: keybind.modifiers || [],
            key: keybind.key || "",
            dispatcher: resolved.dispatcher,
            argument: resolved.argument,
            flags: resolved.flags,
            enabled: true
        };
    }

    // Build a structured bind object from a key + action pair (custom keybinds).
    function makeBindFromKeyAction(keyObj, action) {
        const resolved = resolveBindAction(action, action);
        if (!resolved) return null;
        return {
            modifiers: keyObj.modifiers || [],
            key: keyObj.key || "",
            dispatcher: resolved.dispatcher,
            argument: resolved.argument,
            flags: resolved.flags,
            enabled: true
        };
    }

    function applyKeybindsInternal() {
        // Ensure adapter is loaded.
        if (!Config.keybindsLoader.loaded) {
            console.log("CompositorKeybinds: Esperando que se cargue el adapter...");
            return;
        }

        // Wait for layout to be ready.
        if (!GlobalStates.compositorLayoutReady) {
            console.log("CompositorKeybinds: Esperando que se detecte el layout de OmctlService...");
            return;
        }

        console.log("CompositorKeybinds: Aplicando keybindings (layout: " + GlobalStates.compositorLayout + ")...");

        // Build structured payload.
        let payload = { binds: [], unbinds: [] };

        // First, unbind previous keybinds if we have them stored
        if (hasPreviousBinds) {
            // Unbind previous oms core keybinds
            if (previousOmsBinds.oms) {
                payload.unbinds.push(makeUnbindTarget(previousOmsBinds.oms.launcher));
                payload.unbinds.push(makeUnbindTarget(previousOmsBinds.oms.dashboard));
                payload.unbinds.push(makeUnbindTarget(previousOmsBinds.oms.assistant));
                payload.unbinds.push(makeUnbindTarget(previousOmsBinds.oms.clipboard));
                payload.unbinds.push(makeUnbindTarget(previousOmsBinds.oms.emoji));
                payload.unbinds.push(makeUnbindTarget(previousOmsBinds.oms.notes));
                payload.unbinds.push(makeUnbindTarget(previousOmsBinds.oms.tmux));
                payload.unbinds.push(makeUnbindTarget(previousOmsBinds.oms.wallpapers));
            }

            // Unbind previous oms system keybinds
            if (previousOmsBinds.system) {
                payload.unbinds.push(makeUnbindTarget(previousOmsBinds.system.overview));
                payload.unbinds.push(makeUnbindTarget(previousOmsBinds.system.powermenu));
                payload.unbinds.push(makeUnbindTarget(previousOmsBinds.system.config));
                payload.unbinds.push(makeUnbindTarget(previousOmsBinds.system.lockscreen));
                payload.unbinds.push(makeUnbindTarget(previousOmsBinds.system.tools));
                payload.unbinds.push(makeUnbindTarget(previousOmsBinds.system.screenshot));
                payload.unbinds.push(makeUnbindTarget(previousOmsBinds.system.screenrecord));
                payload.unbinds.push(makeUnbindTarget(previousOmsBinds.system.lens));
                if (previousOmsBinds.system.reload) payload.unbinds.push(makeUnbindTarget(previousOmsBinds.system.reload));
                if (previousOmsBinds.system.quit) payload.unbinds.push(makeUnbindTarget(previousOmsBinds.system.quit));
            }

            // Unbind previous custom keybinds
            for (let i = 0; i < previousCustomBinds.length; i++) {
                const prev = previousCustomBinds[i];
                if (prev.keys) {
                    for (let k = 0; k < prev.keys.length; k++) {
                        payload.unbinds.push(makeUnbindTarget(prev.keys[k]));
                    }
                } else {
                    payload.unbinds.push(makeUnbindTarget(prev));
                }
            }
        }

        // Process core keybinds.
        const oms = Config.keybindsLoader.adapter.oms;

        // Unbind current core keybinds (ensures clean state before rebinding)
        payload.unbinds.push(makeUnbindTarget(oms.launcher));
        payload.unbinds.push(makeUnbindTarget(oms.dashboard));
        payload.unbinds.push(makeUnbindTarget(oms.assistant));
        payload.unbinds.push(makeUnbindTarget(oms.clipboard));
        payload.unbinds.push(makeUnbindTarget(oms.emoji));
        payload.unbinds.push(makeUnbindTarget(oms.notes));
        payload.unbinds.push(makeUnbindTarget(oms.tmux));
        payload.unbinds.push(makeUnbindTarget(oms.wallpapers));

        // Bind current core keybinds
        [oms.launcher, oms.dashboard, oms.assistant, oms.clipboard, oms.emoji, oms.notes, oms.tmux, oms.wallpapers].forEach(bind => {
            const resolved = makeBindFromCore(bind);
            if (resolved) payload.binds.push(resolved);
        });

        // System keybinds
        const system = oms.system;

        // Unbind current system keybinds
        payload.unbinds.push(makeUnbindTarget(system.overview));
        payload.unbinds.push(makeUnbindTarget(system.powermenu));
        payload.unbinds.push(makeUnbindTarget(system.config));
        payload.unbinds.push(makeUnbindTarget(system.lockscreen));
        payload.unbinds.push(makeUnbindTarget(system.tools));
        payload.unbinds.push(makeUnbindTarget(system.screenshot));
        payload.unbinds.push(makeUnbindTarget(system.screenrecord));
        payload.unbinds.push(makeUnbindTarget(system.lens));
        if (system.reload) payload.unbinds.push(makeUnbindTarget(system.reload));
        if (system.quit) payload.unbinds.push(makeUnbindTarget(system.quit));

        // Bind current system keybinds
        [system.overview, system.powermenu, system.config, system.lockscreen, system.tools, system.screenshot, system.screenrecord, system.lens, system.reload, system.quit].forEach(bind => {
            if (!bind) return;
            const resolved = makeBindFromCore(bind);
            if (resolved) payload.binds.push(resolved);
        });

        // Process custom keybinds (keys[] and actions[] format).
        const customBinds = Config.keybindsLoader.adapter.custom;
        if (customBinds && customBinds.length > 0) {
            for (let i = 0; i < customBinds.length; i++) {
                const bind = customBinds[i];

                // Check if bind has the new format
                if (bind.keys && bind.actions) {
                    // Unbind all keys first (always unbind regardless of layout)
                    for (let k = 0; k < bind.keys.length; k++) {
                        payload.unbinds.push(makeUnbindTarget(bind.keys[k]));
                    }

                    // Only create binds if enabled
                    if (bind.enabled !== false) {
                        // For each key, bind only compatible actions
                        for (let k = 0; k < bind.keys.length; k++) {
                            for (let a = 0; a < bind.actions.length; a++) {
                                const action = bind.actions[a];
                                // Check if this action is compatible with the current layout
                                if (isActionCompatibleWithLayout(action)) {
                                    const resolved = makeBindFromKeyAction(bind.keys[k], action);
                                    if (resolved) payload.binds.push(resolved);
                                }
                            }
                        }
                    }
                } else {
                    // Fallback for old format (shouldn't happen after normalization)
                    payload.unbinds.push(makeUnbindTarget(bind));
                    if (bind.enabled !== false) {
                        const resolved = makeBindFromCore(bind);
                        if (resolved) payload.binds.push(resolved);
                    }
                }
            }
        }

        storePreviousBinds();

        // Send structured payload via omctl keybinds-batch.
        console.log("CompositorKeybinds: Enviando keybinds-batch (" + payload.unbinds.length + " unbinds, " + payload.binds.length + " binds)");
        compositorProcess.command = ["omctl", "config", "keybinds-batch", JSON.stringify(payload)];
        compositorProcess.running = true;
    }

    property Connections configConnections: Connections {
        target: Config.keybindsLoader
        function onFileChanged() {
            applyKeybinds();
        }
        function onLoaded() {
            applyKeybinds();
        }
        function onAdapterUpdated() {
            applyKeybinds();
        }
    }

    // Re-apply keybinds when layout changes
    property Connections globalStatesConnections: Connections {
        target: GlobalStates
        function onCompositorLayoutChanged() {
            console.log("CompositorKeybinds: Layout changed to " + GlobalStates.compositorLayout + ", reapplying keybindings...");
            applyKeybinds();
        }
        function onCompositorLayoutReadyChanged() {
            if (GlobalStates.compositorLayoutReady) {
                applyKeybinds();
            }
        }
    }

    // property Connections compositorConnections: Connections {
    //     target: OmctlService
    //     function onRawEvent(event) {
    //         if (event.name === "configreloaded") {
    //             console.log("CompositorKeybinds: Detectado configreloaded, reaplicando keybindings...");
    //             applyKeybinds();
    //         }
    //     }
    // }

    Component.onCompleted: {
        // Apply immediately if loader is ready.
        if (Config.keybindsLoader.loaded) {
            applyKeybinds();
        }
    }
}
