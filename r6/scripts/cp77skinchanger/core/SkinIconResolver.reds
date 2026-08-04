// * Резолвер іконок скінів: кастомні поля TweakDB -> fallback HudIcon.
// *
// * Для кастомних скінів модер додає в TweakXL YAML:
// *   wssSkinIconPath: !resource "my_mod\\icons\\my_skin.inkatlas"
// *   wssSkinIconPart: my_icon_part_name
// *
// * Якщо полів нема — використовується стандартний HudIcon зброї.

public abstract class WSSIconResolver {

  // * Встановлює іконку на inkImage. Повертає true якщо іконку знайдено.
  public static func ApplyIcon(variantTDBID: TweakDBID, icon: ref<inkImage>) -> Bool {
    let idStr: String = TDBID.ToStringDEBUG(variantTDBID);

    let pathFlat = TweakDBInterface.GetFlat(TDBID.Create(idStr + ".wssSkinIconPath"));
    let partFlat = TweakDBInterface.GetFlat(TDBID.Create(idStr + ".wssSkinIconPart"));

    if IsDefined(pathFlat) && IsDefined(partFlat) {
      let path: ResRef = FromVariant<ResRef>(pathFlat);
      let part: CName = FromVariant<CName>(partFlat);
      if ResRef.IsValid(path) && NotEquals(part, n"") {
        icon.SetAtlasResource(path);
        icon.SetTexturePart(part);
        return true;
      }
    }

    // * fallback: HudIcon з TweakDB — однаковий силует для всіх варіантів тієї ж зброї
    let weaponRecord = TweakDBInterface.GetWeaponItemRecord(variantTDBID);
    if IsDefined(weaponRecord) {
      let hudIcon = weaponRecord.HudIcon();
      if IsDefined(hudIcon) {
        icon.SetAtlasResource(hudIcon.AtlasResourcePath());
        icon.SetTexturePart(hudIcon.AtlasPartName());
        return true;
      }
    }

    return false;
  }
}
