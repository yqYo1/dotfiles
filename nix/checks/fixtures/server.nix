{
  hosts = [
    "server-a"
    "server-b"
  ];
  features = [ ../../features/dsh-web.nix ];
  settings.services.dshWeb.port = 31080;
}
