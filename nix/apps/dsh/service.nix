{ lib, ... }:

{
  services.dshWeb.port = lib.mkDefault 30304;
}
