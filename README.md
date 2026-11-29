<div align="center">
  <h1>System App</h1>
  <p><strong>A personal operating system for turning scattered thoughts into structured action.</strong></p>
  <p>Flutter · Dart · Python · Flask · PostgreSQL · OpenAI</p>
  <p>Documents · Connected knowledge · Tasks · AI · Automations</p>
  <a href="https://www.youtube.com/watch?v=OBXt5zYx2eI"><img src="docs/media/main.png" alt="System App personal management workspace on desktop and iPhone" width="900" /></a>
  <p><a href="https://www.youtube.com/watch?v=OBXt5zYx2eI">Watch a Demo</a></p>
</div>

## The idea

System App brings notes, knowledge, and responsibilities into one connected workspace. Rich documents hold live tasks, linked information, images, tables, and charts; an integrated AI agent works with that same content, while scheduled workflows keep recurring processes moving.

Built around **capture first, organize later**, the app is designed to reduce mental load: preserve the full context, surface what matters now, and turn information into action without losing where it came from.

<p align="center">
  <a href="docs/media/architecture-overview.png"><img src="docs/media/architecture-overview.png" alt="System App architecture: Flutter client, Flask backend, AI agent, automation worker, storage, and workspace file structure" width="800" /></a>
</p>

## The experience

### A workspace around your life

Build a home for your projects, routines, and knowledge. Topics bring related documents together, with flexible layouts that keep the right context in view. Inside each document, continuous writing flows around tasks, information cards, images, tables, and charts—with formatting and visual styles to make each space your own.

<p align="center">
  <a href="docs/media/workspace-project.png"><img src="docs/media/workspace-project.png" alt="Project workspace with rich documents, images, information cards, and tasks" width="40%" /></a>
  <a href="docs/media/workspace-mindset.png"><img src="docs/media/workspace-mindset.png" alt="Mindset topic with images, goals, and formatted notes" width="40%" /></a>
  <a href="docs/media/workspace-life-area.png"><img src="docs/media/workspace-life-area.png" alt="Cat Care topic with tasks, charts, tables, and information cards" width="40%" /></a>
</p>
<p align="center"><sub>Project workspace · Personal process · Life area — click any image to enlarge</sub></p>

### AI actions and an agent that works with your content

**Write a prompt** to ask the agent to find information or update your documents—for example, “Go over all my processes and update the plan and tasks using my notes.” **Create an AI action** to save a recurring instruction with its own name, icon, and shortcut, such as finding the right file for a new note. **Review the diff dialog** to compare current and suggested content and accept or reject individual changes, or choose direct application when running the action.

<p align="center">
  <a href="docs/media/agent-prompt.png"><img src="docs/media/agent-prompt.png" alt="Writing a natural-language prompt to the agent" width="40%" /></a>
  <a href="docs/media/agent-action.png"><img src="docs/media/agent-action.png" alt="Creating a reusable AI action with a name, icon, and shortcut" width="40%" /></a>
  <a href="docs/media/agent-diff.png"><img src="docs/media/agent-diff.png" alt="Diff dialog comparing current and suggested document content" width="40%" /></a>
</p>
<p align="center"><sub>Write a prompt · Create an AI action · Review the diff</sub></p>

### More ways to organize and act

**Task views.** Bring tasks from different topics into focused sections for repeating routines and one-time work. Completing a task here updates the same task in its original document.

**Automations.** Schedule ordered workflows that combine AI actions with creating or filling documents, resetting tasks, and archiving files. A weekly process can update plans from your notes and prepare the next review.

**Object mapping.** Explore linked information across documents in an interactive map. Arrange nodes, filter by tags, and open editable cards while keeping every idea connected to its source.

<p align="center">
  <a href="docs/media/task-views.png"><img src="docs/media/task-views.png" alt="Weekly task view with routine sections and completed tasks" width="40%" /></a>
  <a href="docs/media/automations.png"><img src="docs/media/automations.png" alt="Automation builder with a weekly schedule and ordered actions" width="40%" /></a>
  <a href="docs/media/object-map.png"><img src="docs/media/object-map.png" alt="Connected information map with an expanded editable card" width="40%" /></a>
</p>
<p align="center"><sub>Task views · Automations · Object mapping</sub></p>

### On your phone · with notifications

Take the workspace with you through a dedicated iOS interface: drawer navigation, one document at a time, and touch-friendly editing. English and Hebrew support extends across the interface and writing experience.

Section reminders and an app-icon badge surface tasks that need attention. With remote notifications configured, reminders can arrive while the app is closed; the badge reflects the number of sections needing attention and updates as work is completed. The app refreshes current content when you return.

<p align="center">
  <a href="docs/media/phone-documents.png"><img src="docs/media/phone-documents.png" alt="Browsing workspace documents on iPhone" width="23%" /></a>
  <a href="docs/media/phone-navigation.png"><img src="docs/media/phone-navigation.png" alt="iPhone navigation drawer with topics and task views" width="23%" /></a>
  <a href="docs/media/phone-editing.png"><img src="docs/media/phone-editing.png" alt="Editing task text on iPhone with the Hebrew keyboard" width="23%" /></a>
</p>
<p align="center"><sub>Documents on the go · Topic and view navigation · Touch editing</sub></p>

## Architecture

The [interactive code map](docs/architecture/system-map.html) shows how the Flutter and Flask units communicate through API contracts. Each diagram gives every unit its own box and shows the main calls between units.

- [Flutter unit diagram](docs/architecture/frontend-units.svg) and [source index](system_app_front_end/lib/README.md)
- [Flask unit diagram](docs/architecture/backend-units.svg) and [source index](system_app_back_end/areas/README.md)

Two views explain how the system fits together: its main parts and content structure, followed by the AI and automation execution flow.

### 1 · System structure

The workspace connects three layers: **documents that hold context**, **views that surface tasks and knowledge**, and **AI tools that work across that content**. The diagram shows the product structure; arrows describe containment or how one part uses another.

```mermaid
flowchart TB
    Workspace["Workspace"]

    subgraph Content["Documents and content"]
        Topics["Topics<br/>Projects · Processes · Life areas"]
        Files["Files<br/>Plans · Journals · Notes · Logs"]
        Text["Continuous text<br/>Headings · Formatting · Lists"]
        Embeds["Embedded objects"]
        Tasks["Task lists + tasks"]
        Info["Information cards"]
        Media["Images · Tables · Charts"]
        Topics -->|Contain| Files
        Files -->|Combine| Text
        Files -->|Reference| Embeds
        Embeds --> Tasks
        Embeds --> Info
        Embeds --> Media
    end

    subgraph Views["Focus and navigation"]
        Home["Home<br/>Journal + files brought from topics"]
        TaskViews["Task views<br/>Sections · Routines · One-time work"]
        Map["Objects map<br/>Linked information across files"]
    end

    subgraph Intelligence["AI and recurring work"]
        Agent["Agent + saved AI actions<br/>Find · Create · Edit · Review"]
        Automations["Automations<br/>Schedules + ordered steps"]
        Automations -->|Run AI steps through| Agent
    end

    Workspace --> Topics
    Workspace --> Home
    Workspace --> TaskViews
    Workspace --> Map
    Workspace --> Automations
    Home -.->|Shows existing files| Files
    TaskViews -.->|Organize the same tasks| Tasks
    Map -.->|Connects| Info
    Agent -.->|Works across| Files
    Automations -.->|Create, fill, archive| Files

    classDef structure fill:#DBEAFE,stroke:#2563EB,color:#172554
    classDef content fill:#D1FAE5,stroke:#059669,color:#064E3B
    classDef ai fill:#EDE9FE,stroke:#7C3AED,color:#2E1065
    classDef workflow fill:#FEF3C7,stroke:#D97706,color:#78350F
    class Workspace,Topics,Files,Home,TaskViews,Map structure
    class Text,Embeds,Tasks,Info,Media content
    class Agent ai
    class Automations workflow
    style Content fill:#F0FDF4,stroke:#059669,color:#064E3B
    style Views fill:#EFF6FF,stroke:#2563EB,color:#172554
    style Intelligence fill:#FAF5FF,stroke:#7C3AED,color:#2E1065
```

**One connected content model.** Files store text and object references; each object owns its content. Home displays existing files, task views reference existing tasks, and the objects map connects information cards across documents.

**Implementation.** Flutter provides the macOS and iOS interfaces. A Flask API on Render connects the client to PostgreSQL and image storage; shared domain services support editing, AI actions, and scheduled workflows. Document synchronization merges local and remote text, with revision checks guarding against stale file writes.

### 2 · AI actions and scheduled workflows

Manual prompts, saved actions, and scheduled AI steps share the same agent pipeline. Automations also run ordinary application operations, in order, with execution history. The configured AI mode determines whether proposed file edits are applied, queued for review, or returned without application.

```mermaid
flowchart TB
    Manual["User prompt or saved AI action"] --> Agent["Shared agent runner<br/>Workspace context + tools"]
    Cron["Minute automation cron"] --> Steps["Due automation<br/>Resolve scope · Run ordered steps"]
    Steps -->|AI step| Agent
    Steps -->|System step| Ops["Create · Fill · Archive files<br/>Reset tasks · Bring file to Home"]
    Agent <--> Model["OpenAI Responses API"]
    Agent <--> Tools["Find · Read · Create · Connect · Edit<br/>Expand object pointers into agent text"]
    Tools --> Proposal["Proposed file edits<br/>Validate text + object references"]
    Proposal --> Mode{"Configured mode"}
    Mode -->|Review| Review["Saved pending review<br/>User keeps or rejects changes"]
    Review -->|Finish| Save["Preserve previous content<br/>Apply document + object updates"]
    Mode -->|Direct apply| Save
    Mode -->|Notify only| Result["Return proposed content"]
    Ops --> Data[("Workspace data")]
    Save --> Data
    Steps --> History[("Automation run history<br/>Results · Errors · Next run")]

    classDef client fill:#DBEAFE,stroke:#2563EB,color:#172554
    classDef logic fill:#EDE9FE,stroke:#7C3AED,color:#2E1065
    classDef data fill:#D1FAE5,stroke:#059669,color:#064E3B
    classDef workflow fill:#FEF3C7,stroke:#D97706,color:#78350F
    class Manual,Result client
    class Agent,Ops,Model,Tools,Proposal logic
    class Save,Data,History data
    class Cron,Steps,Mode,Review workflow
```

The agent reads expanded document content and writes through a shared validation and apply path. Review presents readable document differences, while archived files remain read-only to the agent. Scheduled steps stop at the first error, retaining earlier results; schedules use Israel local time with the next execution stored in UTC.

## Project structure

- [`system_app_front_end/`](system_app_front_end/) — Flutter client, editor, task views, and responsive application shells.
- [`system_app_back_end/`](system_app_back_end/) — Flask API, SQLAlchemy models, agent tools, and automation runner.
- [`content/`](content/) — versioned production-agent instructions synchronized into the database.
- [`DEVELOPMENT.md`](DEVELOPMENT.md) — development workflow, area map, and documentation index.

Each application defines its own product units under `features/` and shares technical services through `infrastructure/`. Flutter wires its units together in `lib/app/`. Flask does the same in `application/`, with `app.py` as the deployment entry point. Each unit has an `AREA.md` and an architecture diagram alongside its code.

## Development

The current version is under active development. See [`BACKLOG.md`](BACKLOG.md) for known gaps and [`DEVELOPMENT.md`](DEVELOPMENT.md) for setup and deployment guidance.

With dependencies and backend configuration in place, run each service in a separate terminal:

```bash
# Backend
cd system_app_back_end
python app.py
```

```bash
# Frontend
cd system_app_front_end
flutter pub get
flutter run -d macos
```

Validation commands:

```bash
cd system_app_back_end
python -m pytest
```

```bash
cd system_app_front_end
dart analyze lib
```

For Render, use `system_app_back_end` as the web service root with the existing Gunicorn configuration. A separate Cron Job runs `python scripts/run_automations.py` every minute from that directory; see the [automation documentation](system_app_back_end/features/automations/AREA.md).

Remote iPhone notifications use a separate minute cron and Apple push credentials; see [notification setup](system_app_back_end/docs/PUSH_NOTIFICATIONS.md).
