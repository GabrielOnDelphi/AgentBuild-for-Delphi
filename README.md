<p align="center"><img src="logo.png" alt="AgentBuild for Delphi logo" width="160"></p>

# AgentBuild for Delphi

A wrapper around MSBuild for Delphi projects, made for AI coding agents such as Claude.  
Dramatically decreases the token cost by converting the huge MSBuild log into one short JSON result.

**[Read the full article: what it does, how much it saves, how to set it up](https://gabrielmoraru.com/my-delphi-code/agentbuild-for-delphi/)**

## Usage

```bash
AgentBuild.exe W:\MyProject\MyProject.dproj --config=Release
```

## It compiles. But does it work?

AgentBuild tells your AI agent that the program compiles.  
[Autopilot for Delphi](https://gabrielmoraru.com/my-delphi-code/autopilot-for-delphi/) does the next step: it lets the agent test the running program.  
The agent clicks the buttons, types into the edit boxes, reads the labels and takes screenshots, in VCL and FMX programs.

## Documentation

The options, the JSON output and the configuration: [Documentation.md](Documentation.md).

## License

Project based on [delphi-compiler](https://github.com/JavierusTk/delphi-compiler) by JavierusTk. Up to date, with extra options, marked *(local)* in the documentation.
