{
  hosts = [ "hermes-vm" ];
  features = [ ../features/dsh-web.nix ];
  settings.services.dshWeb.publicHost = "hermes-dsh.yqyoi.dev";
}
