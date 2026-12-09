{ config, lib, ... }:

let
  zshCompletionDir = "${config.xdg.dataHome}/zsh/site-functions";

  generatedZshCompletions = [
    "podman completion zsh"
    "tailscale completion zsh"
  ];
in
{
  home.activation.generateExternalZshCompletions = lib.hm.dag.entryAfter [ "writeBoundary" ] (
    let
      normalizeZshCompletionEntry =
        entry: if builtins.isString entry then { generate = entry; } else entry;

      inferCmdFromGenerate =
        entry:
        let
          normalized = normalizeZshCompletionEntry entry;
        in
        if normalized ? cmd then
          normalized.cmd
        else
          let
            parts = lib.filter (part: part != "") (lib.splitString " " normalized.generate);
          in
          if parts == [ ] then
            throw "generatedZshCompletions entry must have non-empty generate command"
          else
            lib.head parts;

      inferCompletionFile =
        entry:
        let
          normalized = normalizeZshCompletionEntry entry;
          cmd = inferCmdFromGenerate normalized;
        in
        normalized.file or "_${cmd}";

      generators = lib.concatMapStringsSep "\n" (
        rawEntry:
        let
          entry = normalizeZshCompletionEntry rawEntry;
          cmd = inferCmdFromGenerate entry;
          completionFile = inferCompletionFile entry;
          outputPath = "${zshCompletionDir}/${completionFile}";
          shellCommand = "${entry.generate} > ${lib.escapeShellArg outputPath}";
        in
        ''
          if command -v ${lib.escapeShellArg cmd} >/dev/null 2>&1; then
            if ! sh -c ${lib.escapeShellArg shellCommand}; then
              echo "warning: failed to generate zsh completion for ${cmd}" >&2
              rm -f ${lib.escapeShellArg outputPath}
            fi
          fi
        ''
      ) generatedZshCompletions;
    in
    ''
      PATH="${config.home.path}/bin:/usr/local/bin:/usr/bin:/bin:$PATH"
      export PATH

      run mkdir -p ${lib.escapeShellArg zshCompletionDir}
      ${generators}
    ''
  );
}
