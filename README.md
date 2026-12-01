<p align="center">
  <img src="assets/ga-logo.png" alt="GA Logo" width="160" />
</p>

<h1 align="center"><strong>GA Memory Cleaner</strong></h1>

<p align="center">
<image align="center">
  <img width="600" height="630"  alt="image" src="https://github.com/user-attachments/assets/7b51d850-26ac-4207-a640-75aafc0bada5" />
</image>
</p>
<p>
  A Windows RAM monitoring and working-set trimming utility by GeOrGe Adel. It provides a desktop interface for reviewing process memory use and optionally trimming the working sets of selected processes. An optional Windows service can perform scheduled cleanup in the background.
</p>
> **Important:** This tool does not close or terminate applications. It asks Windows to trim process working sets. Windows may bring those pages back when an application needs them, so this is temporary memory management, not a substitute for adding RAM or fixing an application with a memory leak. Trimming can make applications slower while they reload data.

## Features

- Shows total physical RAM, current memory load, and available memory.
- Lists running processes with estimated working-set size and lets you choose which ones to trim.
- Offers an Applications Only view and an option to include system processes.
- Supports manual cleanup, automatic list refresh, and an optional timer for selected processes.
- Includes an optional Windows service for scheduled background cleanup.
- Provides a dark Windows Forms interface with a system-tray menu.

The desktop app starts with eligible processes selected. Review the selection and uncheck anything you want to leave alone before choosing **Clean**. The app requests administrator rights so it can access more processes.

## Download and run

The repository includes two prebuilt Windows executables:

- `GAMemoryCleaner.exe` — the executable expected by the build and optional service installer.
- `GAMemoryCleaner-Updated.exe` — an additional prebuilt version supplied with the project.

Download the repository files or choose an executable from the [Releases](../../releases) page when one is available. Run the desktop app on Windows. The program may request administrator approval to trim other processes.

## Build from source

Requirements: Windows PowerShell, .NET Framework tools available on the system, and an internet connection the first time the build script installs the `ps2exe` PowerShell module.

```powershell
.\Build-Exe.ps1
```

The script compiles `MemoryCleaner.ps1` into `GAMemoryCleaner.exe` in the same folder and uses `app.ico` for the icon when available.

## Optional background service

The service is separate from the desktop app. Installing it creates the **GeOrGe Adel MC** Windows service, runs it as LocalSystem, and configures it to start automatically with Windows. It performs its first cleanup about 30 seconds after startup and then follows its configured interval (10 minutes by default). The service works across eligible processes rather than using the desktop app's checkbox selection. A small protected-process list and an editable exclusion list are applied.

Run PowerShell as Administrator from this folder:

```powershell
.\Install-Service.ps1
```

To remove the service:

```powershell
.\Install-Service.ps1 -Uninstall
```

Service settings and logs are stored under `%ProgramData%\GeOrGe Adel MC\`. Review `config.ini` there to enable or disable the service, set the interval, set a minimum RAM-load threshold, or exclude process names. The service option is not required to use the desktop application.

## Project files

- `MemoryCleaner.ps1` — desktop application source.
- `Build-Exe.ps1` — builds the desktop executable with `ps2exe`.
- `Install-Service.ps1` — installs or removes the optional scheduled Windows service.
- `app.ico` — application icon.
- `GAMemoryCleaner.exe`, `GAMemoryCleaner-Updated.exe` — supplied Windows builds.

## بالعربية

**GA Memory Cleaner** أداة لويندوز لمراقبة استخدام الذاكرة وعرض العمليات الجارية. تقدر تختار عمليات وتطلب من ويندوز تقليل الـ **working set** الخاص بها. البرنامج لا يغلق العمليات ولا يحذف ملفات، وقد يعيد ويندوز تحميل البيانات إلى الذاكرة عند الحاجة؛ لذلك قد يكون التحسن مؤقتًا وقد تصبح بعض التطبيقات أبطأ قليلًا أثناء إعادة تحميل بياناتها.

التطبيق المكتبي يتيح التنظيف اليدوي أو المؤقت للعمليات المحددة. أما خدمة ويندوز الاختيارية فتعمل تلقائيًا في الخلفية حسب إعداداتها، وتتعامل مع العمليات المؤهلة عمومًا، لا مع اختيارات واجهة التطبيق. راجع قائمة العمليات قبل التنظيف، وشغّل المثبت بصلاحيات المسؤول فقط إذا كنت تريد تثبيت الخدمة.

## License

No license file is included yet. Add a license before inviting others to reuse or redistribute the source code.
