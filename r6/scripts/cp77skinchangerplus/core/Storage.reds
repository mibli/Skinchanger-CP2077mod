import RedFunctions.*

enum SCPStorageWriteMode {
  Truncate = 0,
  Append = 1
}

// Keep the existing paths, including the user's skins-only preference.
// RedFunctions reads at most 2000 lines and writes a complete line array.
// Bound append logs to that limit and let the existing rotating loggers
// roll at either their original size threshold or the line limit.
class SCPStorage extends IScriptable {
  public func GetFile(name: String) -> ref<SCPStorageFile> {
    let file = new SCPStorageFile();
    file.SetName(name);
    return file;
  }

  public func Exists(name: String) -> Bool {
    return RedFunc.FileExists("r6/storages/shared/" + name);
  }
}

class SCPStorageFile extends IScriptable {
  private let m_name: String;

  public func SetName(name: String) -> Void {
    this.m_name = name;
  }

  private func ReadLines() -> array<String> {
    let lines: array<String>;
    if RedFunc.FileExists("r6/storages/shared/" + this.m_name) {
      lines = RedFunc.ReadTextFile("r6/storages/shared/" + this.m_name, 2000);
    }
    return lines;
  }

  public func ReadAsText() -> String {
    let lines = this.ReadLines();
    let text: String = "";
    for line in lines {
      text += line + "\n";
    }
    return text;
  }

  public func GetSize() -> Uint64 {
    let lines = this.ReadLines();
    let size: Uint64 = Cast<Uint64>(0);
    if ArraySize(lines) >= 2000 {
      // Trigger rotation before the next write exceeds the reader's limit.
      return Cast<Uint64>(524289);
    }
    for line in lines {
      size += Cast<Uint64>(StrLen(line) + 1);
    }
    return size;
  }

  public func WriteText(text: String, mode: SCPStorageWriteMode) -> Bool {
    let lines: array<String>;
    let added = StrSplit(text, "\n");
    if Equals(mode, SCPStorageWriteMode.Append) && RedFunc.FileExists("r6/storages/shared/" + this.m_name) {
      lines = this.ReadLines();
    }
    // The writer supplies line terminators, so do not add a trailing empty line.
    if ArraySize(added) > 0 && Equals(added[ArraySize(added) - 1], "") {
      ArrayErase(added, ArraySize(added) - 1);
    }
    for line in added {
      ArrayPush(lines, line);
    }
    while ArraySize(lines) > 2000 {
      ArrayErase(lines, 0);
    }
    return RedFunc.WriteStorageFile("shared/" + this.m_name, lines);
  }
}
