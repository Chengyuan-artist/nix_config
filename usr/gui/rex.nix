{ ... }:
let
  initLua = ''
    -- Remote hosts
    rex.host({
      label = "archkxh",
      endpoints = { "ssh://tso.archkxh" },
      icon = "desktopcomputer",
    })

    -- Window & tabs
    rex.unbind("ctrl+cmd+f", "client.window.fullscreen.toggle")
    rex.bind("shift+cmd+f", "client.window.fullscreen.toggle")

    rex.unbind("shift+cmd+]", "client.tab.next")
    rex.unbind("ctrl+tab", "client.tab.next")
    rex.unbind("shift+cmd+[", "client.tab.previous")
    rex.unbind("ctrl+shift+tab", "client.tab.previous")
    rex.bind("ctrl+shift+right", "client.tab.next")
    rex.bind("ctrl+shift+]", "client.tab.next")
    rex.bind("ctrl+shift+left", "client.tab.previous")
    rex.bind("ctrl+shift+[", "client.tab.previous")

    -- Sidebar & key forwarding
    rex.bind("alt+a", "client.sidebar.activity.toggle")
    rex.bind("alt+s", "client.key.forward")

    -- Pane focus
    rex.unbind("alt+left", "pane.send_key")
    rex.unbind("alt+right", "pane.send_key")
    rex.unbind("alt+cmd+left", "pane.focus.left")
    rex.unbind("alt+cmd+right", "pane.focus.right")
    rex.unbind("alt+cmd+up", "pane.focus.up")
    rex.unbind("alt+cmd+down", "pane.focus.down")
    rex.unbind("cmd+]", "pane.focus_next")
    rex.unbind("cmd+[", "pane.focus_previous")
    rex.bind("alt+left", "pane.focus.left")
    rex.bind("alt+right", "pane.focus.right")
    rex.bind("alt+up", "pane.focus.up")
    rex.bind("alt+down", "pane.focus.down")
    rex.bind("alt+]", "pane.focus_next")
    rex.bind("alt+[", "pane.focus_previous")

    -- Pane move, float & close
    rex.unbind("alt+shift+cmd+left", "pane.move.left")
    rex.unbind("alt+shift+cmd+right", "pane.move.right")
    rex.unbind("alt+shift+cmd+up", "pane.move.up")
    rex.unbind("alt+shift+cmd+down", "pane.move.down")
    rex.unbind("alt+cmd+enter", "pane.float")
    rex.unbind("alt+cmd+m", "pane.minimize_floating")
    rex.unbind("cmd+w", "pane.close")
    rex.bind("alt+shift+left", "pane.move.left")
    rex.bind("alt+shift+right", "pane.move.right")
    rex.bind("alt+shift+up", "pane.move.up")
    rex.bind("alt+shift+down", "pane.move.down")
    rex.bind("alt+shift+enter", "pane.float")
    rex.bind("alt+shift+m", "pane.minimize_floating")
    rex.bind("alt+q", "pane.close")

    -- Keep prompt navigation on the shortcuts freed by the custom pane bindings.
    rex.unbind("cmd+up", "client.prompt.previous")
    rex.unbind("cmd+down", "client.prompt.next")
    rex.bind("alt+cmd+up", "client.prompt.previous")
    rex.bind("alt+cmd+down", "client.prompt.next")

    -- Send modified arrow keys to the focused terminal.
    rex.bind("cmd+up", "pane.send_key", { key = "ctrl+up" })
    rex.bind("cmd+down", "pane.send_key", { key = "ctrl+down" })
  '';
in
{
  xdg.configFile."rex/init.lua".text = initLua;
}
