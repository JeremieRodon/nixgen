{
  lib,
  stdenvNoCC,
  makeWrapper,
  installShellFiles,
  scdoc,
  shellcheck,
  versionCheckHook,
  coreutils,
  gawk,
  git,
  jq,
}:
stdenvNoCC.mkDerivation {
  pname = "nixgen";
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ./.;
    fileset = ./src;
  };

  nativeBuildInputs = [
    makeWrapper
    installShellFiles
    scdoc
  ];

  dontConfigure = true;

  buildPhase = ''
    runHook preBuild
    scdoc < src/nixgen.1.scd > nixgen.1
    runHook postBuild
  '';

  doCheck = true;
  nativeCheckInputs = [ shellcheck ];
  checkPhase = ''
    runHook preCheck
    shellcheck src/nixgen.sh src/nixgen-completion.bash
    runHook postCheck
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 src/nixgen.sh $out/bin/nixgen
    wrapProgram $out/bin/nixgen \
      --prefix PATH : ${
        lib.makeBinPath [
          coreutils
          gawk
          git
          jq
        ]
      }
    installShellCompletion --cmd nixgen --bash src/nixgen-completion.bash
    installManPage nixgen.1
    runHook postInstall
  '';

  doInstallCheck = true;
  nativeInstallCheckInputs = [ versionCheckHook ];

  meta = {
    description = "Keep NixOS generations and git history in sync with one tag per generation";
    homepage = "https://github.com/JeremieRodon/nixgen";
    license = lib.licenses.mit;
    maintainers = [ ];
    mainProgram = "nixgen";
    platforms = lib.platforms.linux;
  };
}
