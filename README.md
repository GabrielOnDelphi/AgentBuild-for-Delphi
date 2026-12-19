<p align="center"><img src="logo.png" alt="AgentBuild for Delphi logo" width="160"></p>

# AgentBuild for Delphi

A wrapper around MSBuild for Delphi projects, made for AI coding agents such as Claude.
It turns the long MSBuild log into one short JSON result, so the agent reads less and spends fewer tokens.

The program is still called `delphi-compiler.exe`.

It is a fork of [delphi-compiler](https://github.com/JavierusTk/delphi-compiler) by JavierusTk, with extra options, marked *(local)* in the documentation.
One change alters behaviour: the default MSBuild target is `/t:rebuild`, not upstream's `/t:build`.

## What it does

1. Runs PreBuild events from the `.dproj` (if defined)
2. Invokes MSBuild via RAD Studio's `rsvars.bat` to compile a `.dproj` project
3. Runs PostBuild events (if defined, only after a pass — `ok`/`hints`/`warnings` — and never in workspace or `--test` mode; a defined event that does not run is reported as `skipped` with its reason)
4. Parses the compiler output (errors, warnings, hints) and MSBuild task errors (`MSBnnnn`); a failed MSBuild run is never reported as a pass
5. Enriches each issue with source code context around the error line
6. Optionally looks up undeclared identifiers and missing files
7. Outputs everything as a single JSON object to stdout

## Usage

```
delphi-compiler.exe <project.dproj> [options]
```

The project path can be either Windows (`W:\path\project.dproj`) or Linux/WSL (`/mnt/w/path/project.dproj`) format.

Options and the project path may appear **in any order**, and an argument that is not recognized is an error (`invalid`, exit 2) — never silently ignored. `--version` and `--help` are informational in **any** position: they print and exit 0 without compiling.

### Example

```bash
delphi-compiler.exe W:\MyProject\MyProject.dproj --config=Release --max-errors=5
```

## Documentation

All of it is in [Documentation.md](Documentation.md):

- [Options](Documentation.md#options)
- [JSON output](Documentation.md#json-output): an example of a successful build and of a failed one
- [Status values](Documentation.md#status-values): what each `status` in the JSON means
- [Configuration](Documentation.md#configuration): how the program finds RAD Studio, and how to pick one of [several Delphi versions](Documentation.md#multiple-delphi-versions)
- [Local changes](Documentation.md#local-changes-this-fork-compared-to-upstream-v116): what this fork adds to upstream
- [Details proven from the source](Documentation.md#details-proven-from-the-source-local-fork)
- [Building from source](Documentation.md#building-from-source)
- [Project structure](Documentation.md#project-structure)

## License

Based on [delphi-compiler](https://github.com/JavierusTk/delphi-compiler) by JavierusTk.
MIT with Commons Clause. See [LICENSE](LICENSE).
