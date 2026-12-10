# Build `xdg.configFile` entries for subdirectories of a source tree.
{ lib }:
base: names:
lib.genAttrs names (name: {
  source = "${base}/${name}";
  recursive = true;
})
