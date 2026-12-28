{ ... }:
{
  home.file = {
    ".config/dms/plugins/PiSessions/plugin.json".source = ./plugin.json;
    ".config/dms/plugins/PiSessions/PiSessionsDaemon.qml".source = ./PiSessionsDaemon.qml;
    ".config/dms/plugins/PiSessions/PiSessionsWidget.qml".source = ./PiSessionsWidget.qml;
  };
}
