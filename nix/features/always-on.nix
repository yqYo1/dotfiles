{ lib, ... }:

{
  programs.nh.clean.dates = lib.mkOverride 900 "daily";
}
