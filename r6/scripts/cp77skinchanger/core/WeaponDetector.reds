// Без "module" — клас лишається глобальним, це навмисно на етапі дебагу:
// з module-неймспейсом CET Lua-консоль не бачить клас під коротким іменем
// напряму (RTTI мангінг імен), а мод поки що складається з одного файлу,
// конфлікт назв малоймовірний. Повернемось до module-неймспейсу пізніше,
// коли з'явиться кілька класів і буде готовий власний UI замість ручних
// викликів з консолі.

// ============================================================
// Крок 1 (MVP): Визначення зброї в руках гравця
// Файл кладеться в: r6/scripts/cp77skinchanger/core/WeaponDetector.reds
//
// ПІДХІД: офіційно задокументовані патерни з redscript wiki:
//   - @addField(PlayerPuppet) — додає СПРАВЖНЄ поле прямо на клас гравця
//     (https://wiki.redmodding.org/redscript/language/language-features/annotations),
//     тому дані просто живуть в this.поле, без плутанини зі статичними полями
//     класу (звичайні redscript-класи не підтримують мутабельні static let —
//     ми на практиці отримали "unresolved reference", коли пробували так).
//   - @wrapMethod(PlayerPuppet).OnWeaponEquipEvent — перехоплює подію
//     екіпірування зброї (https://wiki.redmodding.org/redscript/references-and-examples/weapons).
//
// Як тестувати:
//   1. Запусти гру з CET.
//   2. Візьми в руки будь-яку зброю (не кулаки) — подія спрацює автоматично,
//      і в лозі одразу з'явиться назва/ID зброї.
//   3. Додатково можна викликати вручну з CET-консолі (~ або F1 → Console):
//        WeaponDetector.LogEquippedWeapon()
//   4. Дивись вивід у вкладці CET, де показуються логи каналу DEBUG
//      (внизу основного вікна CET — не Lua-консоль, LogChannel пише саме туди).
// ============================================================

// Додаємо власні поля прямо на клас гравця (префікс m_wss_, щоб не
// перетнутись з полями інших модів, які теж можуть додавати щось через @addField).
@addField(PlayerPuppet)
public let m_wss_currentWeaponID: ItemID;

@addField(PlayerPuppet)
public let m_wss_hasWeapon: Bool;

public class WeaponDetector extends IScriptable {

  // Ручний виклик з CET-консолі — показує останню відому зброю в руках.
  public static func LogEquippedWeapon() -> Void {
    let player: wref<PlayerPuppet> = GetPlayer(GetGameInstance());
    if !IsDefined(player) {
      LogChannel(n"DEBUG", "[WeaponSkinSwapper] Гравець не знайдений (можливо, ти не в грі).");
      return;
    }

    if !player.m_wss_hasWeapon {
      LogChannel(n"DEBUG", "[WeaponSkinSwapper] Зброю ще не зафіксовано. Візьми будь-яку зброю в руки і спробуй ще раз.");
      return;
    }

    WeaponDetector.LogWeapon(player.m_wss_currentWeaponID, "Активна зброя");
  }

  // Спільна функція логування — використовується і з події, і з ручного виклику.
  public static func LogWeapon(itemID: ItemID, label: String) -> Void {
    let tweakDBID: TweakDBID = ItemID.GetTDBID(itemID);
    let displayName: String = WeaponDetector.GetItemDisplayName(tweakDBID);

    LogChannel(n"DEBUG", "[WeaponSkinSwapper] " + label + ": " + displayName);
    LogChannel(n"DEBUG", "[WeaponSkinSwapper] TweakDBID (тип зброї): " + TDBID.ToStringDEBUG(tweakDBID));
    LogChannel(n"DEBUG", "[WeaponSkinSwapper] ItemID (конкретний інстанс): " + ToString(itemID));
  }

  // Дістає локалізовану назву предмета з TweakDB-запису.
  private static func GetItemDisplayName(tweakDBID: TweakDBID) -> String {
    let record: wref<Item_Record> = TweakDBInterface.GetItemRecord(tweakDBID);
    if IsDefined(record) {
      return GetLocalizedTextByKey(record.DisplayName());
    }
    return "Невідома зброя (запис не знайдено в TweakDB)";
  }
}

// Хук на подію екіпірування зброї — офіційний задокументований патерн.
@wrapMethod(PlayerPuppet)
protected cb func OnWeaponEquipEvent(event: ref<WeaponEquipEvent>) -> Bool {
  let item: wref<ItemObject> = event.item;
  if IsDefined(item) {
    this.m_wss_currentWeaponID = item.GetItemID();
    this.m_wss_hasWeapon = true;
    WeaponDetector.LogWeapon(this.m_wss_currentWeaponID, "Заеквіплено зброю");
  }
  return wrappedMethod(event);
}

// ============================================================
// Якщо знову знадобиться дослідити RTTI гравця через CET:
//
//   player = Game.GetPlayer()
//   dmp = Dump(player, false)
//   dmpstr = tostring(dmp)
//   for line in dmpstr:gmatch("[^\n]+") do if line:find("Weapon") then print(line) end end
//
// ВАЖЛИВО: пам'ятай, що не все видиме через Dump() доступне з redscript —
// приватні native-поля видно в Lua-рефлексії, але не в самому redscript.
// ============================================================
