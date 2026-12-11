{ lib, ... }:

{
  services.dshWeb.port = lib.mkDefault 30304;
  services.dshWeb.publicHost = lib.mkDefault "dsh.yqyoi.dev";
}
