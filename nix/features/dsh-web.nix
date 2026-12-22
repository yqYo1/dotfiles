{ lib, ... }:

{
  services.dshWeb.enable = lib.mkOverride 900 true;
}
