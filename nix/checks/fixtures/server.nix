{
  hosts = [
    "server-a"
    "server-b"
  ];
  features = [ ../../features/always-on.nix ];
  settings.services.dshWeb.port = 31080;
}
