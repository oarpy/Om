CLAUDE.md
OM — Operating System Modular Ecosystem
OM is the main executable and modular ecosystem that orchestrates system installation, desktop environments, configuration, automation and AI-powered workflows.
1. PROJECT VISION

OM is a modular Linux ecosystem designed to simplify the installation, configuration, customization and management of Arch Linux-based systems.

The project is composed of three main layers:

OM: The main executable, application entry point and ecosystem coordinator.
OMI (OmInstaller): The independent system installation module.
OMS (OmShell): The independent desktop environment and system customization module.

OM provides a unified interface through which users can access the different modules.

The long-term objective is to build a complete, modular, extensible and maintainable Linux ecosystem.

OM must not become a collection of unrelated scripts. Every component must belong to a clearly defined architecture.

Core philosophy
Modularity.
Independence between components.
Simplicity of use.
Automation.
Reusability.
Consistency.
Extensibility.
User control.
Security.
Maintainability.
2. GENERAL ARCHITECTURE

The ecosystem follows this architecture:

text
OM
│
├── OM CORE
│   ├── Main executable
│   ├── Main TUI
│   ├── Navigation
│   ├── Module dispatcher
│   ├── Configuration
│   ├── Logging
│   └── Shared utilities
│
├── OMI (OmInstaller)
│   ├── Distribution selection
│   │   ├── Arch Linux
│   │   ├── CachyOS
│   │   └── Omarchy
│   │
│   ├── Repository configuration
│   ├── Installation wizard
│   ├── User configuration
│   ├── Timezone
│   ├── Keyboard
│   ├── Disk partitioning
│   └── System installation
│
└── OMS (OmShell)
    ├── Desktop environments
    │   ├── Umbriel
    │   ├── Niri
    │   └── Hyprland
    │
    ├── Appearance
    ├── Packages
    ├── Applications
    ├── AI
    │   ├── Skills
    │   ├── Agents
    │   ├── Engram
    │   └── Orchestrators
    │
    └── Commands


OM Core is the central entry point.

OMI and OMS are independent modules coordinated by OM.

3. MAIN EXECUTABLE — OM

OM must be the primary executable of the ecosystem.

The user must be able to install and launch OM through:

bash
curl -fsSL https://install.oarpy.com/om | bash


The remote installation script must work as a bootstrap.

It must:

Detect the system environment.
Verify the basic requirements.
Download the OM application.
Verify the downloaded release and its integrity.
Install OM in the appropriate location.
Configure the executable.
Launch OM when appropriate.

The bootstrap must remain lightweight.

It must not contain the complete implementation of OMI or OMS.

3.1 Main menu

When OM starts, it must display a TUI with the following options:

text
          OM ECOSYSTEM

   ┌────────────────────────────┐
   │                            │
   │       OmInstaller          │
   │                            │
   │       OmShell              │
   │                            │
   │       Update OM            │
   │                            │
   │       Exit                 │
   │                            │
   └────────────────────────────┘

          Select an option


The interface must allow users to:

Launch OMI.
Launch OMS.
Update OM.
Exit the application.

Only available and compatible modules should be offered.

If a module is not installed, OM may offer an appropriate installation or download action.

3.2 Main executable responsibilities

The main executable is responsible for:

Initializing OM.
Loading global configuration.
Detecting the environment.
Detecting available modules.
Initializing the TUI.
Handling user navigation.
Dispatching execution to the selected module.
Managing application-level errors.
Returning control to the main menu when a module finishes.

OM Core must not contain the internal implementation of OMI or OMS.

4. MODULE INDEPENDENCE

This is one of the most important architectural requirements.

OMI and OMS must be completely independent functional modules.

OMI must not require OMS.

OMS must not require OMI.

Both modules must be independently installable, executable, maintainable and testable.

4.1 OMI independence

OMI must be able to install a supported Linux distribution without requiring OMS.

It must not install OMS automatically.

4.2 OMS independence

OMS must be able to configure a compatible existing Linux installation without requiring OMI.

It must not assume that the operating system was installed using OMI.

4.3 Shared functionality

If both modules need common functionality, that functionality must be implemented in OM Core or in explicitly shared libraries.

Examples:

Logging.
Validation.
System detection.
Package manager detection.
Filesystem utilities.
Configuration handling.

Never create direct dependencies between internal OMI and OMS implementations.

4.4 Optional relationship

OM may detect whether OMI or OMS is installed and provide integration options.

However, this relationship must always remain optional.

5. OM CORE — FIRST DEVELOPMENT PRIORITY

The first development phase must focus exclusively on OM Core.

Do not begin implementing the complete OMI or OMS functionality before the core architecture is working.

The first objective is to create a functional application with:

A working executable.
A consistent TUI.
A main menu.
Module detection.
Module dispatching.
Basic configuration.
Logging.
Error handling.
Two independent test modules.
5.1 Core architecture

The core must be divided into logical responsibilities.

Main application

Responsible for initializing and running OM.

TUI

Responsible for displaying menus, navigation, dialogs and visual components.

Dispatcher

Responsible for detecting and launching modules.

Configuration

Responsible for global application configuration.

Libraries

Responsible for reusable system functions.

Module registry

Responsible for identifying available modules and their metadata.

5.2 Module registry

OM must have a simple and extensible mechanism for discovering available modules.

Each module should expose metadata such as:

Module ID.
Display name.
Version.
Description.
Entry point.
Compatibility.
Availability.

The registry must not contain the internal logic of modules.

Avoid hardcoding module behavior throughout the core.

5.3 First functional milestone

The first milestone is considered complete when:

OM starts successfully.
The main TUI is displayed.
OMI and OMS appear as available modules.
Selecting OMI launches its independent test entry point.
Selecting OMS launches its independent test entry point.
Both modules can return control to OM.
The application handles invalid selections.
Errors are handled without unexpectedly terminating the entire application.

At this stage, OMI and OMS can be simple placeholders.

The purpose is to validate the architecture before implementing real functionality.

6. OMI — OM INSTALLER

OMI is the module responsible for operating system installation.

It must provide a guided TUI installation experience.

6.1 Distribution selection

Initial supported distributions:

Arch Linux.
CachyOS.
Omarchy.

Each distribution must have an independent implementation.

Do not mix distribution-specific installation logic.

New distributions must be addable without rewriting the existing installation architecture.

6.2 Repository configuration

OMI must manage distribution-specific repository configuration.

Responsibilities:

Detect the selected distribution.
Configure the appropriate repositories.
Validate repository availability.
Apply necessary changes.
Handle repository errors.
6.3 Installation wizard

The installation process must provide configuration options for:

Username.
Timezone.
Keyboard layout.
Disk partitioning.
Boot configuration.
System configuration.
Additional installation parameters.

The wizard must validate user input before executing operations.

6.4 Installation safety

Disk partitioning and other destructive operations require explicit user confirmation.

Never execute destructive operations silently.

Never assume a disk or partition based on its position or name.

The user must always understand which disk will be affected.

6.5 Environment selection

OMI must allow users to choose between:

A Wayland-based desktop environment.
A tiling window manager configuration.
A minimal installation without a graphical desktop.

OMI must not require OMS to perform these operations.

7. OMS — OM SHELL

OMS is responsible for configuring and managing the user's Linux desktop environment.

It must work on an already installed and compatible system.

7.1 Desktop environments

Initial options:

Umbriel.
Niri.
Hyprland.

Each environment must have independent installation scripts, package definitions and configuration files.

7.2 Visual identity

OMS's visual direction is the Oms shell (modules/oms/shell) and the Om brand
kit (shared/assets/brand).

The objective is to develop a consistent visual identity for the OM ecosystem.

The design system should include:

Color palettes.
Typography.
Wallpapers.
Icons.
Themes.
Application configurations.
Desktop components.

Visual assets and configuration must remain separated from installation logic.

7.3 Package management

OMS must:

Identify installed packages.
Install missing dependencies.
Separate required and optional packages.
Avoid unnecessary duplicate installations.
Organize packages by environment and functionality.
7.4 AI subsystem

OMS will eventually include an independent AI subsystem.

Its components are:

Skills

Reusable capabilities and instructions.

Agents

Specialized agents with clearly defined responsibilities.

Engram

Integration with Engram as part of the AI ecosystem.

Its exact integration and responsibilities must be defined before implementation.

Orchestrators

Components responsible for coordinating agents, skills and complex workflows.

AI functionality must remain modular and must not be tightly coupled to desktop installation.

7.5 Command system

OMS should provide commands inspired by the Omarchy experience.

Commands must provide a consistent interface for:

Configuration.
Package management.
Environment management.
System maintenance.
OM functionality.

Do not assume exact compatibility with Omarchy commands without verifying their behavior.

8. PROPOSED REPOSITORY STRUCTURE

Use the following structure as the architectural target.

Do not create every directory and file immediately.

Only create the files needed for the current development phase.

text
om/
│
├── CLAUDE.md
├── README.md
├── LICENSE
├── VERSION
├── CHANGELOG.md
├── Makefile
│
├── om
│
├── bootstrap/
│   ├── install.sh
│   ├── update.sh
│   └── uninstall.sh
│
├── core/
│   ├── main.sh
│   ├── config.sh
│   ├── environment.sh
│   ├── dispatcher.sh
│   ├── registry.sh
│   │
│   ├── tui/
│   │   ├── main-menu.sh
│   │   ├── components.sh
│   │   ├── dialogs.sh
│   │   ├── colors.sh
│   │   └── navigation.sh
│   │
│   └── lib/
│       ├── logging.sh
│       ├── errors.sh
│       ├── validation.sh
│       ├── packages.sh
│       ├── filesystem.sh
│       └── system.sh
│
├── modules/
│   │
│   ├── omi/
│   │   ├── module.conf
│   │   ├── main.sh
│   │   ├── config.sh
│   │   ├── tui/
│   │   ├── distros/
│   │   │   ├── archlinux/
│   │   │   ├── cachyos/
│   │   │   └── omarchy/
│   │   ├── installation/
│   │   └── environments/
│   │
│   └── oms/
│       ├── module.conf
│       ├── main.sh
│       ├── config.sh
│       ├── tui/
│       ├── environments/
│       │   ├── umbriel/
│       │   ├── niri/
│       │   └── hyprland/
│       ├── appearance/
│       ├── packages/
│       ├── ai/
│       │   ├── skills/
│       │   ├── agents/
│       │   ├── engram/
│       │   └── orchestrators/
│       └── commands/
│
├── shared/
│   ├── assets/
│   ├── templates/
│   └── schemas/
│
├── config/
│   └── defaults.conf
│
├── tests/
│   ├── core/
│   ├── omi/
│   ├── oms/
│   └── integration/
│
├── scripts/
│   ├── lint.sh
│   ├── test.sh
│   └── build.sh
│
└── docs/
    ├── architecture.md
    ├── installation.md
    ├── omi.md
    ├── oms.md
    ├── ai.md
    └── development.md


This is the target architecture, not a requirement to generate empty directories.

9. INSTALLATION AND FILESYSTEM CONVENTIONS

The installed application should use the following locations:

Path	Responsibility
/usr/bin/om	Main executable
/opt/om/	Application files
/etc/om/	System-wide configuration
/var/lib/om/	System application state
~/.config/om/	User configuration
~/.local/share/om/	User data and resources

Do not mix source code, application state and user configuration.

Updating OM must not overwrite user configuration.

The installation process must account for permissions and ownership.

10. DEVELOPMENT PRINCIPLES

All development must follow these principles.

10.1 Modularity

Every file and component must have a clearly defined responsibility.

Avoid monolithic Bash scripts.

10.2 Reusability

Reuse existing functions before creating new implementations.

Shared functionality belongs in the core or explicitly shared components.

10.3 Idempotency

Installation and configuration scripts should be safe to execute more than once.

Avoid duplicate configurations and inconsistent states.

10.4 Error handling

All scripts must handle errors explicitly.

Do not silently ignore failed commands.

Use consistent exit codes and logging.

10.5 Portability

Do not assume that every supported distribution has identical package managers, paths or configurations.

Use distribution-specific adapters where necessary.

10.6 Configuration separation

Keep configuration data separate from application logic.

Avoid hardcoding user preferences throughout scripts.

10.7 Security
Never store credentials in plaintext.
Never execute unverified remote scripts.
Validate external input.
Avoid unnecessary root privileges.
Require confirmation for destructive operations.
Avoid exposing sensitive system information in logs.
Verify downloaded application releases.
Do not use unsafe shell evaluation.
11. BASH DEVELOPMENT STANDARDS

Bash is the initial primary implementation language.

All scripts must follow consistent conventions.

Naming

Use lowercase names with hyphens for files.

Use descriptive function names.

Use a consistent naming convention for variables.

Script requirements

Scripts should:

Define their intended Bash compatibility.
Use explicit error handling.
Quote variables appropriately.
Validate arguments.
Avoid unnecessary global variables.
Avoid command injection vulnerabilities.
Provide meaningful error messages.

Use ShellCheck when available.

Validate Bash syntax before considering a script complete.

Dependencies

Do not introduce external dependencies without a clear reason.

Document required external commands.

Check whether a dependency exists before using it.

12. TUI DESIGN GUIDELINES

OM must have a consistent terminal interface.

The visual experience should be shared between OM Core, OMI and OMS.

The TUI must prioritize:

Clarity.
Consistency.
Keyboard navigation.
Readability.
Useful feedback.
Simple interaction.
Accessible error messages.

Reusable visual components should be implemented centrally.

Modules may have their own menus but should follow the same design language.

Do not duplicate TUI component implementations across modules.

The main interface should be independent from the underlying installation logic.

13. TESTING

Testing must be part of the development process.

Core tests

Validate:

Application initialization.
Module discovery.
Module selection.
Dispatcher behavior.
Configuration loading.
Error handling.
Module tests

Each module must be testable independently.

Integration tests

Validate the communication between OM Core and modules.

Bash validation

Use:

bash
bash -n path/to/script.sh
shellcheck path/to/script.sh


Tests must not perform destructive operations on the host system.

Use mocks or isolated test environments whenever appropriate.

14. CLAUDE CODE WORKING RULES

Claude Code must act as the principal software architect and developer of OM.

The following rules are mandatory.

14.1 Before modifying anything

Always:

Inspect the current repository.
Read the existing documentation.
Understand the current architecture.
Identify existing implementations.
Determine which component owns the requested functionality.
Check whether reusable code already exists.

Never assume the repository is empty.

Never overwrite existing functionality without understanding it.

14.2 Implementation discipline
Implement only what the task requires.
Respect the established architecture.
Avoid unnecessary abstractions.
Avoid unnecessary dependencies.
Do not introduce direct OMI/OMS dependencies.
Keep changes focused.
Reuse existing components.
Update documentation when architecture changes.
14.3 No premature implementation

The project must be developed incrementally.

Do not implement future phases unless explicitly requested.

In particular:

Do not build the complete OMI during the Core phase.
Do not build the complete OMS during the Core phase.
Do not implement the AI subsystem during the Core phase.
Do not implement distribution installation before the core architecture is validated.

Future functionality may be represented by simple placeholders and interfaces.

14.4 Decision-making

If an architectural decision is not defined:

Inspect the existing implementation.
Prefer the simplest maintainable solution.
Avoid unnecessary coupling.
Explain important architectural decisions.
Ask before introducing a decision that significantly changes the project direction.

Do not invent specifications for undefined components.

14.5 After every implementation

Report:

What was implemented.
Files created.
Files modified.
Tests executed.
Validation results.
Known limitations.
Suggested next step.

Do not claim that something works unless it has been validated.

15. DEVELOPMENT ROADMAP

The project must follow these phases.

PHASE 1 — OM CORE

Current development priority.

Build the application foundation.

Scope:

Main executable.
Application initialization.
Main TUI.
Navigation.
Module registry.
Module discovery.
Dispatcher.
Configuration.
Logging.
Error handling.
OMI placeholder.
OMS placeholder.
Core tests.
Phase 1 completion criteria

OM must start and display its main menu.

The user must be able to select OMI or OMS.

Both selections must launch independent test modules.

Both modules must be able to return control to OM.

No real operating system installation or desktop configuration is required at this stage.

PHASE 2 — OMI

Implement the actual OmInstaller functionality.

Scope:

Distribution detection.
Distribution selection.
Repository configuration.
Installation wizard.
User configuration.
Timezone.
Keyboard.
Disk partitioning.
Boot configuration.
System installation.
PHASE 3 — OMS CORE

Implement the actual OmShell foundation.

Scope:

OMS TUI.
Environment selection.
Package manager.
Configuration manager.
Environment detection.
Component management.
PHASE 4 — DESKTOP ENVIRONMENTS

Implement:

Umbriel.
Niri.
Hyprland.
Visual identity.
Themes.
Wallpapers.
Fonts.
Icons.
Applications.
PHASE 5 — AI ECOSYSTEM

Implement:

Skills.
Agents.
Engram integration.
Orchestrators.
PHASE 6 — DISTRIBUTION AND RELEASES

Implement:

Remote bootstrap.
Release management.
Updates.
Installation and uninstallation.
Version management.
Documentation.
Distribution improvements.
16. CURRENT TASK PRIORITY

When starting work on this repository, the first task is:

Build OM Core and validate the independent module architecture.

Do not start with OMI installation scripts.

Do not start with OMS desktop configurations.

Do not start with AI integration.

The first deliverable must be a working OM application with a TUI and two independent placeholder modules.

The architecture must make future development straightforward without requiring a complete rewrite.

17. DEFINITION OF DONE

A task is considered complete only when:

The requested functionality is implemented.
The architecture is respected.
Existing functionality is not unintentionally broken.
Relevant tests pass.
Bash scripts pass syntax validation.
ShellCheck issues are addressed when applicable.
Errors are handled.
Documentation is updated when necessary.
The implementation is reported accurately.
18. FINAL PROJECT PRINCIPLE

OM is an ecosystem, not an installer script.

OM is the central executable.

OMI installs the operating system.

OMS builds and manages the desktop environment.

AI extends the capabilities of the ecosystem.

Every component must remain modular, maintainable and independently extensible.

Build the foundation correctly before building the ecosystem on top of it.
