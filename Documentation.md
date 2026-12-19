# AgentBuild for Delphi - documentation

The full reference of `AgentBuild.exe`: its options, its JSON output and its configuration.
After them come the sections for a reader who maintains or changes this fork.
What the program does and how to set it up: [the article on gabrielmoraru.com](https://gabrielmoraru.com/my-delphi-code/agentbuild-for-delphi/).

## Command line

```
AgentBuild.exe <project.dproj> [options]
```

- The project path can be in Windows format (`W:\path\project.dproj`) or in Linux/WSL format (`/mnt/w/path/project.dproj`).
- Options and the project path may appear in any order.
- An argument that is not recognized is an error (`invalid`, exit 2), never silently ignored.
- The PostBuild event runs only after a pass (`ok`, `hints`, `warnings`), and never in workspace or `--test` mode. A defined event that does not run is reported as `skipped`, with its reason.

## Options

| Option | Default | Description |
|--------|---------|-------------|
| `--config=NAME` | `Debug` | Build configuration. **(local)** Any config name of the `.dproj` (`PreRelease`, ...), not only `Debug` and `Release`. A name the `.dproj` does not list is refused (`invalid`, exit 2); upper/lower case is fixed to the `.dproj` spelling. Only letters, digits, `_`, `-` and `.`. For a name the `.dproj` does not list, or with other characters, use `--property=Config=X` (not checked). |
| `--platform=Win32\|Win64\|Linux64` | `Win32` | Target platform. **(local)** For any other platform (Android64, ...) use `--property=Platform=X`. |
| `--test` | off | Compile to a per-process temp folder, DCUs included (don't overwrite existing output); the PostBuild event is not run. **(local)** The folder is `<EXE folder>\Temp\TestBuilds\<PID>`, not upstream's `W:\temp\compilar\<PID>`; folders older than one day are deleted at the start of the next `--test` run. |
| `--max-errors=N` | `3` | Max errors to include in output (1-10) |
| `--context-lines=N` | `5` | Lines of source context around each error (0-20) |
| `--raw` | off | Echo raw MSBuild output to stderr |
| `--full` | off | List warning/hint items in `issues` too (default: error items only; warnings/hints stay as counters plus `issues_omitted`) |
| `--wsl` | off | Output file paths in Linux format (`/mnt/x/...`) |
| `--version` | — | In **any** position: print `{"tool": "AgentBuild", "version": "...", "cmx_ws_contract": N}` and exit 0 (no compile). Every JSON output also carries a `version` field. **(local)** The local EXE has no version resource, so `--version` is the only way to read the version; `cmx_ws_contract` is `0`, which marks the local stand-in for `CmxWorkspace.Detect.pas`. |
| `--help` | — | In **any** position: print usage, notes, exit codes and the option table as JSON, and exit 0 (no compile). |
| `--property=Name=Value` | — | **(local)** Pass an arbitrary MSBuild property, forwarded as one quoted `/p:"Name=Value"`. Repeatable. The quoting keeps a value containing `;` inside ONE property, and `$(...)` still evaluates. Emitted last, so `--property=Config=PreRelease` overrides `--config` and `--property=Platform=Android64` overrides `--platform` (MSBuild: last `/p:` wins); the JSON `config` and `platform` fields then name the overriding value. |
| `--define=SYMBOL` | — | **(local)** Shorthand for `--property=DCC_Define=SYMBOL;$(DCC_Define)`. Repeatable. Adds a conditional define without editing the `.dproj`. |


## JSON Output

### Successful compilation

```json
{
  "status": "ok",
  "project": "MyProject.dproj",
  "project_path": "W:\\MyProject\\MyProject.dproj",
  "config": "Release",
  "platform": "Win32",
  "output": "W:\\MyProject\\Win32\\Release\\MyProject.exe",
  "time_ms": 2340,
  "exit_code": 0,
  "errors": 0,
  "warnings": 0,
  "hints": 0,
  "issues": []
}
```

### Compilation with errors

```json
{
  "status": "error",
  "project": "MyProject.dproj",
  "project_path": "W:\\MyProject\\MyProject.dproj",
  "config": "Debug",
  "platform": "Win32",
  "time_ms": 1580,
  "exit_code": 1,
  "errors": 1,
  "warnings": 0,
  "hints": 0,
  "issues": [
    {
      "type": "error",
      "code": "E2003",
      "file": "W:\\MyProject\\MainForm.pas",
      "line": 42,
      "column": 5,
      "message": "Undeclared identifier: 'DoSomething'",
      "context": [
        "  40:   begin",
        "  41:     Result := 0;",
        "  42: >>> DoSomething(Value);",
        "  43:     Exit;",
        "  44:   end;"
      ]
    }
  ]
}
```

### Good to know

- `output` appears only when the binary file exists on disk.
- A warning that MSBuild promotes to an error (`error W1000:`) counts as an error.
- A build that runs longer than 25 seconds is killed, with status `build_failed`. To change the limit, see [Build timeout](#build-timeout).

### Status values

| Status | Meaning |
|--------|---------|
| `ok` | Compiled successfully, no issues |
| `hints` | Compiled successfully, only hints |
| `warnings` | Compiled successfully, warnings present |
| `error` | Compilation or an MSBuild task failed (issue code `MSBnnnn`). **(local)** Upstream's `MSBUILD_EXIT` issue does not exist here: that case is `build_failed`. |
| `output_locked` | Output binary locked by another process: NOT compiled (`errors` is 0, or 1 for the `MSB3061` naming the locked file). Also printed on stderr. |
| `build_failed` | **(local) NOT a successful build.** MSBuild exited non-zero and no error line explains it: a timeout kill, a custom `<Error>` without an `MSBnnnn` code, an unrecognized format. `errors: 0` means "nothing to count", not "code is clean". `output_message` says which case it was. Also printed on stderr. Exit code 1. |
| `prebuild_error` | PreBuild event failed (compilation not attempted) |
| `postbuild_error` | Sources compiled, but the `.dproj` PostBuild event failed (exit 1: the declared build did not complete) |
| `invalid` | Bad command-line arguments |
| `internal_error` | Unexpected failure (MSBuild not found, etc.) |

## Configuration

The compiler auto-detects RAD Studio from the Windows registry. To override or configure optional features, create a `AgentBuild.env` file next to the executable:

```env
# Required: path to rsvars.bat (auto-detected from registry if not set)
RSVARS_PATH=C:\Program Files (x86)\Embarcadero\Studio\23.0\bin\rsvars.bat

# Optional: always output Linux-style paths
WSL=true

# Optional: kill a build that runs longer than this many seconds (default 25)
MSBUILD_TIMEOUT_SECONDS=120
```

Settings can also be provided as environment variables (environment variables take precedence over the `.env` file).

### Build timeout

**(local)** A build that runs longer than **25 seconds** is killed, together with every process it started.
The result is `build_failed`, exit code 1, and `output_message` names the limit.

25 seconds fits the author's projects. **If your project takes longer to compile, raise the limit** with `MSBUILD_TIMEOUT_SECONDS`, in `AgentBuild.env` or as an environment variable.
It takes a whole number from 1 to 86400 (24 hours); any other value is refused (`internal_error`, exit 3).

The limit covers the MSBuild run only. A PreBuild or PostBuild event has its own fixed limit of 60 seconds.

### Multiple Delphi versions

To select a specific RAD Studio version, set `RSVARS_PATH` to its `rsvars.bat`. If only one version is installed, it is auto-detected. If multiple are found, you must set the path explicitly.

| Delphi | Codename | Studio version |
|--------|----------|---------------|
| 13 | Florence | 37.0 |
| 12 | Athens | 23.0 |
| 11 | Alexandria | 22.0 |
| 10.4 | Sydney | 21.0 |
| 10.3 | Rio | 20.0 |

Example for Delphi 11:

```env
RSVARS_PATH=C:\Program Files (x86)\Embarcadero\Studio\22.0\bin\rsvars.bat
```

Or as a one-off environment variable:

```bash
RSVARS_PATH='C:\Program Files (x86)\Embarcadero\Studio\22.0\bin\rsvars.bat' AgentBuild.exe MyProject.dproj
```

## Local changes (this fork, compared to upstream v1.16)

Two changes alter behavior:

- The default MSBuild target is `/t:rebuild`, not upstream's `/t:build`.
- A build that runs longer than **25 seconds** is killed. If your project needs more time, raise `MSBUILD_TIMEOUT_SECONDS`: see [Build timeout](#build-timeout).

Each change, its reason and its test are in `CHANGELOG.md`, under the `+gm.N` versions.

| Change | Since | What it does |
|--------|-------|--------------|
| `--property=Name=Value` | `1.11+gm.1` | Passes any MSBuild property, as one quoted `/p:"Name=Value"`, last on the command line. |
| `--define=SYMBOL` | `1.11+gm.1` | Adds a conditional define without editing the `.dproj`. |
| Default target `/t:rebuild` | `1.11+gm.1` | Upstream uses `/t:build`. An incremental build may skip a DCU when only the defines changed, and then report a false pass. |
| Status `build_failed` | `1.11+gm.1` | MSBuild failed and no error line explains it. Upstream reports this as `error` with an `MSBUILD_EXIT` issue. `output_message` tells apart: timeout kill, compiled-then-a-later-step-failed, compiler never ran. Exit code 1. |
| `output_message` on its own | `1.11+gm.1` | Printed also when no binary exists, not only under `output`. |
| `--test` folder beside the EXE | `1.11+gm.1`, `gm.4` | `<EXE folder>\Temp\TestBuilds\<PID>` instead of upstream's `W:\temp\compilar\<PID>`, which fails with `MSB3191` on a PC without a `W:` drive (upstream issue 4, still open). Folders older than one day are deleted at the next `--test` run. |
| `/p:ProductVersion` supplied | `1.11+gm.2` | Read from the Delphi install, so `$(ProductVersion)` in an output path matches the IDE (`37.0_Win32_Debug`, not `_Win32_Debug`). |
| Platform `Linux64` | `1.11+gm.3` | Accepted by `--platform` and as a positional keyword; the output name has no extension. |
| `--property=Config=X` / `Platform=X` reported | `1.11+gm.3`, `gm.5` | The JSON `config` and `platform`, the build-event lookup and the output-age check use the value MSBuild really built. |
| Output check per platform | `1.11+gm.5` | A bare `.dpr` name on the dcc line means the project folder; a `DeployFile` entry counts only for the built platform; on platforms other than Win32/Win64/Linux64 no file of another platform is checked. Fixes a false `output_locked`. |
| Duplicate filter keeps distinct warnings | `1.11+gm.6`, `1.16+gm.1` | Two different warnings with the same file, line and code are both counted (49 W1033 on one `.dpk` line). `MSBnnnn` errors keep upstream's key, so their continuation lines still join. |
| `CmxWorkspace.Detect.pas` stand-in | `1.16+gm.1` | Upstream v1.12+ compiles in a unit from the author's private `cmx-slots` repository. The local stand-in always reports "no slot"; `--workspace=ROOT` still works. `--version` shows `cmx_ws_contract: 0`. |
| `--help` lists the local options | `1.16+gm.1` | Also names `build_failed` in the exit codes. |
| Units `Compiler.*` | `1.16+gm.1` (T4) | Upstream's Spanish `Compilar.*` units renamed to English. Upstream `Compilar.X.pas` = our `Compiler.X.pas`. The temp file `__compilar_event_<PID>__.bat` keeps its name. |
| `--config=` takes any config name | `1.16+gm.2` (T2), checked since `1.16+gm.3` | `--config=PreRelease` works; upstream accepts only `Debug` and `Release`. The name must be a config of the `.dproj`: a mistyped name is `invalid` (exit 2) and the error lists the configs; a name that differs only in upper/lower case gets the `.dproj` spelling. |
| Build timeout of 25 seconds | `1.16+gm.4` | Upstream: 5 minutes, and a hung build was never killed. Set it with `MSBUILD_TIMEOUT_SECONDS`. |
| Program renamed to `AgentBuild.exe` | `1.16+gm.5` | Upstream: `delphi-compiler.exe`. The settings file is now `AgentBuild.env`, and `--version` prints `"tool": "AgentBuild"`. |
| Accented and other non-English names | `1.16+gm.6` | Folders, build events and ANSI source files with such names work. Before: `internal_error`, a false `output_locked`, or a missing `context`. An identifier inside a compiler message can still show `?`: the Delphi compiler itself drops the character. |
| Version `<upstream>+gm.N` | `1.11+gm.1` | `--version` tells the local build apart from upstream. |

> **This build is a local fork** of upstream v1.16, with the options marked *(local)* and other local changes.
> Upstream v1.12+ needs `CmxWorkspace.Detect.pas` from the author's private `cmx-slots` repository; this fork compiles a local stand-in of that unit, which always reports "no slot".
> `--version` prints the local version, which is `COMPILER_VERSION` in `Compiler.Types.pas`.
> `CHANGELOG.md` lists every local change (`1.11+gm.1` and later) and the reason for each.

## Building from source

Requires RAD Studio 12 (Delphi 12 Athens) or later.

Locally, build with `c:\Delphi\AgentBuild for Delphi\Build.cmd` (Release Win32).
Never build this project with `AgentBuild.exe` itself: the `.dproj` writes the EXE into its own folder, and the Clean step cannot delete the running EXE, so the result is `output_locked`.
`Build.cmd` renames the running EXE to `AgentBuild.old.exe` first, which Windows allows.
Plain MSBuild does no such rename and fails while another session uses the compiler:

```bash
msbuild AgentBuild.dproj /p:Config=Release /p:Platform=Win32
```

## Project structure

```
AgentBuild.dpr           Main project file
CmxWorkspace.Detect.pas       (local) Stand-in for the private cmx-slots unit: always "no slot"
Compiler.Args.pas             Command-line argument parsing
Compiler.Config.pas           Configuration (.env, registry, auto-detection)
Compiler.Context.pas          Source code context extraction for errors
Compiler.MSBuild.pas          MSBuild invocation
Compiler.Output.pas           JSON output formatting
Compiler.Parser.pas           Compiler output parsing
Compiler.PathUtils.pas        Linux/Windows path conversion (WSL support)
Compiler.ProjectInfo.pas      .dproj parsing and output path resolution
Compiler.TextCoding.pas       (local) Code pages: program output, batch files, source files
Compiler.Types.pas            Type definitions
Compiler.BuildEvents.pas      PreBuild/PostBuild event parsing and execution
```
