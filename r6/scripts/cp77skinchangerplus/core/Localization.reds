import Codeware.Localization.*
import Codeware.UI.*

class SCPLocaleEntry extends IScriptable {
  public let locale: String;
  public let key: String;
  public let value: String;

  public static func Create(locale: String, key: String, value: String) -> ref<SCPLocaleEntry> {
    let self = new SCPLocaleEntry();
    self.locale = locale;
    self.key = key;
    self.value = value;
    return self;
  }
}

abstract class SCPLocalization {
  public static func Text(key: String) -> String {
    let service = SCPLocalizationService.Get();
    if !IsDefined(service) {
      return key;
    }

    return service.GetText(key);
  }

  public static func Text1(key: String, token1: String, value1: String) -> String {
    let text = SCPLocalization.Text(key);
    return SCPLocalization.ReplaceToken(text, token1, value1);
  }

  public static func Text2(key: String, token1: String, value1: String, token2: String, value2: String) -> String {
    let text = SCPLocalization.Text1(key, token1, value1);
    return SCPLocalization.ReplaceToken(text, token2, value2);
  }

  public static func VariantLabel(rawLabel: String) -> String {
    let lowered = StrLower(rawLabel);

    if StrCmp(lowered, "arasaka 2020") == 0 {
      return SCPLocalization.Text("variant.arasaka_2020");
    }
    if StrCmp(lowered, "arasaka 2077") == 0 {
      return SCPLocalization.Text("variant.arasaka_2077");
    }
    // Single words (Military, Neon, Pimp...) are "look.<word>" entries now, see LookLabel.
    return rawLabel;
  }

  // A look's name as the picker shows it ("Neon 2", "Basic Aldecaldos"), translated word by word:
  // each word that has a "look.<word>" entry is replaced, numbers and unknown words stay as they are.
  // Translators get one entry per word instead of one per look (there are ~400 looks, ~40 words).
  public static func LookLabel(rawLabel: String) -> String {
    let special: String = SCPLocalization.VariantLabel(rawLabel);
    let words: array<String>;
    let result: String = "";
    let key: String;
    let text: String;
    let i: Int32 = 0;
    if StrCmp(special, rawLabel) != 0 {
      return special;
    }
    words = StrSplit(rawLabel, " ");
    while i < ArraySize(words) {
      if StrLen(words[i]) > 0 {
        key = "look." + StrLower(words[i]);
        text = SCPLocalization.Text(key);
        if StrCmp(text, key) == 0 {
          text = words[i];
        }
        if StrLen(result) > 0 {
          result += " ";
        }
        result += text;
      }
      i += 1;
    }
    return result;
  }

  public static func ReplaceToken(text: String, token: String, value: String) -> String {
    return StrReplace(text, "{" + token + "}", value);
  }

  // How much smaller to draw a fixed-size button or label so this language's text fits: "fit.<key>" in the
  // language file, measured with the game's own fonts by tools\check-text-fit.py --write. English has none (1.0).
  public static func FitScale(key: String) -> Float {
    let fitKey: String = "fit." + key;
    let text: String = SCPLocalization.Text(fitKey);
    let scale: Float;
    if StrLen(text) == 0 || StrCmp(text, fitKey) == 0 {
      return 1.0;
    }
    scale = StringToFloat(text, 1.0);
    if scale < 0.4 || scale > 1.0 {
      return 1.0;
    }
    return scale;
  }

  public static func FitSize(key: String, size: Int32) -> Int32 {
    return Cast<Int32>(Cast<Float>(size) * SCPLocalization.FitScale(key));
  }

  // A Codeware SimpleButton's label (child "label", 50 px unless set) at its designed size x the fit scale.
  public static func FitButton(button: ref<SimpleButton>, key: String, size: Int32) -> Void {
    let root: ref<inkCompoundWidget>;
    let label: ref<inkText>;
    if !IsDefined(button) {
      return;
    }
    root = button.GetRootWidget() as inkCompoundWidget;
    if !IsDefined(root) {
      return;
    }
    label = root.GetWidgetByPathName(n"label") as inkText;
    if IsDefined(label) {
      label.SetFontSize(SCPLocalization.FitSize(key, size));
    }
  }
}

class SCPLocalizationService extends ScriptableService {
  private let m_overrideLocale: String;
  private let m_entries: array<ref<SCPLocaleEntry>>;

  public static func Get() -> ref<SCPLocalizationService> {
    return GameInstance.GetScriptableServiceContainer().GetService(n"SCPLocalizationService") as SCPLocalizationService;
  }

  // English is registered here as the fallback, from the generated SCPEnglishTexts (core\LocalizationEnglish.reds,
  // made from localization\en.json by tools\make-localization.py - edit en.json, never the generated file).
  // A second or two later localization.lua resets this and loads en.json plus the player's language file.
  private func OnLoad() {
    this.Reset();
    SCPEnglishTexts.Register(this);
  }

  public func Reset() -> Void {
    this.m_overrideLocale = "auto";
    ArrayClear(this.m_entries);
  }

  public func SetOverrideLocale(locale: String) -> Void {
    this.m_overrideLocale = this.NormalizeLocale(locale);
  }

  public func SetEntry(locale: String, key: String, value: String) -> Void {
    ArrayPush(this.m_entries, SCPLocaleEntry.Create(this.NormalizeLocale(locale), key, value));
  }

  public func GetResolvedLocaleForSync() -> String {
    return this.ResolveLocale();
  }

  // The player's language exactly ("zh-cn"), then its first two letters ("zh"), then English, then the key.
  public func GetText(key: String) -> String {
    let locale = this.ResolveLocale();
    let text = this.FindText(locale, key);

    if StrLen(text) == 0 && StrLen(locale) > 2 {
      text = this.FindText(StrMid(locale, 0, 2), key);
    }
    if StrLen(text) > 0 {
      return text;
    }

    text = this.FindText("en", key);
    if StrLen(text) > 0 {
      return text;
    }

    return key;
  }

  private func ResolveLocale() -> String {
    let detectedLocale: String;

    if StrLen(this.m_overrideLocale) > 0 && StrCmp(this.m_overrideLocale, "auto") != 0 {
      return this.m_overrideLocale;
    }

    detectedLocale = this.NormalizeLocale(NameToString(LocalizationSystem.GetInstance(GetGameInstance()).GetInterfaceLanguage()));
    if StrLen(detectedLocale) > 0 && StrCmp(detectedLocale, "auto") != 0 {
      return detectedLocale;
    }

    return "en";
  }

  private func FindText(locale: String, key: String) -> String {
    let i = 0;

    while i < ArraySize(this.m_entries) {
      if StrCmp(this.m_entries[i].locale, locale) == 0 && StrCmp(this.m_entries[i].key, key) == 0 {
        return this.m_entries[i].value;
      }
      i += 1;
    }

    return "";
  }

  private func NormalizeLocale(rawLocale: String) -> String {
    let normalized = StrLower(rawLocale);
    let code: String;

    normalized = StrReplace(normalized, "_", "-");

    if StrLen(normalized) == 0 || StrCmp(normalized, "auto") == 0 {
      return "auto";
    }

    if StrCmp(normalized, "english") == 0 {
      return "en";
    }

    // The game's own codes are kept whole ("zh-cn", "zh-tw", "pt-br", "en-us"): Simplified and Traditional
    // Chinese must not collapse into one "zh". GetText falls back to the first two letters on its own.
    if StrLen(normalized) >= 2 {
      return normalized;
    }

    return "auto";
  }
}

// The mod's version, bumped together with init.lua's on every release (was the "mod.version" text entry).
public abstract class SCPModInfo {
  public static func Version() -> String {
    return "1.7.10";
  }
}
