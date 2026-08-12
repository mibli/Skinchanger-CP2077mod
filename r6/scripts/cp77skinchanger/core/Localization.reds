import Codeware.Localization.*

class WSSLocaleEntry extends IScriptable {
  public let locale: String;
  public let key: String;
  public let value: String;

  public static func Create(locale: String, key: String, value: String) -> ref<WSSLocaleEntry> {
    let self = new WSSLocaleEntry();
    self.locale = locale;
    self.key = key;
    self.value = value;
    return self;
  }
}

abstract class WSSLocalization {
  public static func Text(key: String) -> String {
    let service = WSSLocalizationService.Get();
    if !IsDefined(service) {
      return key;
    }

    return service.GetText(key);
  }

  public static func Text1(key: String, token1: String, value1: String) -> String {
    let text = WSSLocalization.Text(key);
    return WSSLocalization.ReplaceToken(text, token1, value1);
  }

  public static func Text2(key: String, token1: String, value1: String, token2: String, value2: String) -> String {
    let text = WSSLocalization.Text1(key, token1, value1);
    return WSSLocalization.ReplaceToken(text, token2, value2);
  }

  public static func VariantLabel(rawLabel: String) -> String {
    let lowered = StrLower(rawLabel);

    if StrCmp(lowered, "arasaka 2020") == 0 {
      return WSSLocalization.Text("variant.arasaka_2020");
    }
    if StrCmp(lowered, "arasaka 2077") == 0 {
      return WSSLocalization.Text("variant.arasaka_2077");
    }
    if StrCmp(lowered, "military") == 0 {
      return WSSLocalization.Text("variant.military");
    }
    if StrCmp(lowered, "krausser") == 0 {
      return WSSLocalization.Text("variant.krausser");
    }
    if StrCmp(lowered, "default") == 0 {
      return WSSLocalization.Text("variant.default");
    }
    if StrCmp(lowered, "trauma") == 0 {
      return WSSLocalization.Text("variant.trauma");
    }
    if StrCmp(lowered, "neon") == 0 {
      return WSSLocalization.Text("variant.neon");
    }
    if StrCmp(lowered, "pimp") == 0 {
      return WSSLocalization.Text("variant.pimp");
    }

    return rawLabel;
  }

  public static func ReplaceToken(text: String, token: String, value: String) -> String {
    return StrReplace(text, "{" + token + "}", value);
  }
}

class WSSLocalizationService extends ScriptableService {
  private let m_overrideLocale: String;
  private let m_entries: array<ref<WSSLocaleEntry>>;

  public static func Get() -> ref<WSSLocalizationService> {
    return GameInstance.GetScriptableServiceContainer().GetService(n"WSSLocalizationService") as WSSLocalizationService;
  }

  // ============================================================
  // ВИПРАВЛЕНО: раніше m_entries завжди був порожнім - ніхто ніде не
  // викликав SetEntry(), тому GetText() завжди падав у фолбек і
  // повертав сирий ключ (побачили наживо в грі: "BUTTON.WEAPON_SKIN"
  // замість людяного тексту). Заповнюємо базові англійські тексти
  // прямо тут, при завантаженні сервісу - цього достатньо для MVP,
  // повноцінне завантаження перекладів з файлу можна додати пізніше.
  // ============================================================
  private func OnLoad() {
    this.Reset();
    this.RegisterDefaultEnglishTexts();
  }

  private func RegisterDefaultEnglishTexts() -> Void {
    this.SetEntry("en", "button.weapon_skin", "Weapon Skin");
    this.SetEntry("en", "button.close", "Close");
    this.SetEntry("en", "popup.title", "Skin Changer");
    this.SetEntry("en", "popup.selection", "{model} ({baseId})");
    this.SetEntry("en", "popup.selection_none", "No weapon selected.");
    this.SetEntry("en", "popup.selection_crafted_suffix", " [crafted]");
    this.SetEntry("en", "popup.hint", "Choose a skin to apply. Stats, tier, and installed mods are preserved.");
    this.SetEntry("en", "popup.empty_select_weapon", "Select a weapon in your inventory first.");
    this.SetEntry("en", "popup.empty_no_family", "No skin family found for this weapon.");
    this.SetEntry("en", "popup.empty_no_targets", "No alternate skins found for this weapon.");
    this.SetEntry("en", "popup.status_send_failed", "Failed to send the swap command. Try again.");
    this.SetEntry("en", "popup.message_remove_attachments", "Remove blocking attachments (e.g. scope) before changing the skin.");
    this.SetEntry("en", "popup.iconic_not_supported", "Skin changing for Iconic weapons is not currently supported.");
    this.SetEntry("en", "popup.iconic_no_custom", "No custom skins found for this weapon. Use 'Unlock Iconic Skins' to enable NPC weapon variants.");
    this.SetEntry("en", "popup.iconic_unlock_warning", "Each Iconic weapon has its own tier, damage, and unique abilities baked in.\n\nUnlocking lets you swap between Kongou, Seraph, Dex, Pride and other family variants - but each has different stats. This is not standard gameplay.\n\nDo you want to unlock all Iconic variants for this weapon family?");
    this.SetEntry("en", "button.unlock_iconic", "Unlock Iconic Skins");
    this.SetEntry("en", "button.confirm", "Confirm");
    this.SetEntry("en", "popup.crafted_warning", "This weapon is crafted. Changing its skin will convert it to a standard preset.");
    this.SetEntry("en", "popup.suffix_crafted_base", " (crafted base)");
    this.SetEntry("en", "popup.suffix_current_reroll", " (current)");

    this.SetEntry("en", "mod.version", "1.0.0");
    this.SetEntry("en", "mod.author", "s1spa");

    // Односкладові варіанти проходять через WSSLocalization.VariantLabel(),
    // яка шукає саме ці ключі — без них лейбл лишався сирим "VARIANT.NEON" тощо.
    this.SetEntry("en", "variant.default", "Default");
    this.SetEntry("en", "variant.neon", "Neon");
    this.SetEntry("en", "variant.military", "Military");
    this.SetEntry("en", "variant.pimp", "Pimp");
    this.SetEntry("en", "variant.krausser", "Krausser");
    this.SetEntry("en", "variant.trauma", "Trauma Team");
    this.SetEntry("en", "variant.arasaka_2020", "Arasaka (2020)");
    this.SetEntry("en", "variant.arasaka_2077", "Arasaka (2077)");
  }

  public func Reset() -> Void {
    this.m_overrideLocale = "auto";
    ArrayClear(this.m_entries);
  }

  public func SetOverrideLocale(locale: String) -> Void {
    this.m_overrideLocale = this.NormalizeLocale(locale);
  }

  public func SetEntry(locale: String, key: String, value: String) -> Void {
    ArrayPush(this.m_entries, WSSLocaleEntry.Create(this.NormalizeLocale(locale), key, value));
  }

  public func GetResolvedLocaleForSync() -> String {
    return this.ResolveLocale();
  }

  public func GetText(key: String) -> String {
    let locale = this.ResolveLocale();
    let text = this.FindText(locale, key);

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

    detectedLocale = this.NormalizeLocale(NameToString(LocalizationSystem.GetInstance(GetGameInstance()).GetSubtitleLanguage()));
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

    if StrCmp(normalized, "spanish") == 0 || StrCmp(normalized, "latinamericanspanish") == 0 || StrCmp(normalized, "mexican") == 0 {
      return "es";
    }

    if StrLen(normalized) >= 2 {
      code = StrMid(normalized, 0, 2);
      return code;
    }

    return "auto";
  }
}
