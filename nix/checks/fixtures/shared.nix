{
  hosts = [
    "server-a"
    "server-b"
  ];
  features = [ ../../features/dsh-web.nix ];
  settings.services.dshWeb = {
    publicHost = "dsh.example.test";
    port = 31080;
  };
}
