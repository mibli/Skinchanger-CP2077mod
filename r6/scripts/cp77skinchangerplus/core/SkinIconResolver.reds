import RedFileSystem.*

// * Резолвер іконок скінів: кастомні поля TweakDB -> fallback HudIcon.
// *
// * Для кастомних скінів модер додає в TweakXL YAML (TweakXL needs the explicit
// * r"..." / n"..." forms, otherwise it cannot tell the new flats' types):
// *   Items.MySkin.scpSkinIconPath: r"my_mod\icons\my_skin.inkatlas"
// *   Items.MySkin.scpSkinIconPart: n"my_icon_part_name"
// * as their own top-level lines - TweakXL rejects unknown properties inside the
// * record's own block.
// *
// * Якщо полів нема — використовується стандартний HudIcon зброї.

public abstract class SCPIconResolver {

  // Why a number and not a path: TweakXL accepted r"..." path flats, but in game they
  // read back empty as both ResRef and ResourceAsyncRef, while the atlas itself was
  // loaded (diagnosis file, 16 Sep: "depot has literal atlas: true", "flat read as
  // ResRef valid: false"). The CName part flat read fine. So one CName flat carries
  // both, "<atlas number>:<part>" e.g. n"0:pimp1", and the atlas paths live here as
  // literals, which always resolve. The literals are generated into SkinThumbAtlases.reds
  // by thumbs-prototype/scripts/pack_atlases.py, together with the archive.
  // Scope pictures live in their own archive with numbers from 1000 up (SkinScopeThumbAtlases.reds), so
  // they could be added without renumbering - or rebuilding - the weapon atlases.
  // The iconic looks (1.4.0) likewise: their own archive, numbers from 2000 up (SkinIconicThumbAtlases.reds).
  // The looks game patch 2.5 added (1.6.6): their own archive too, numbers from 2100 up (SkinPatch25ThumbAtlases.reds).
  public static func AtlasPath(index: Int32) -> ResRef {
    if index >= SCPPatch25ThumbAtlases.First() {
      return SCPPatch25ThumbAtlases.Path(index);
    }
    if index >= SCPIconicThumbAtlases.First() {
      return SCPIconicThumbAtlases.Path(index);
    }
    if index >= SCPScopeThumbAtlases.First() {
      return SCPScopeThumbAtlases.Path(index);
    }
    return SCPThumbAtlases.Path(index);
  }

  // Written once per session to r6\storages\shared as SkinChangerPlus.diag.txt, so an
  // in-game test records why a thumbnail is blank.
  private static func LogOnce(text: String) -> Void {
    let cache = SCPVariantCache.Get();
    let service = SCPFileSystemService.Get();
    let storage: ref<FileSystemStorage>;
    let file: ref<File>;

    if !IsDefined(cache) || !cache.MarkIconProblemLogged() || !IsDefined(service) {
      return;
    }
    storage = service.GetStorage();
    if !IsDefined(storage) {
      return;
    }
    file = storage.GetFile("SkinChangerPlus.diag.txt");
    if IsDefined(file) {
      file.WriteText(text, FileSystemWriteMode.Truncate);
    }
  }

  private static func Diagnose(idStr: String, index: Int32, part: CName) -> String {
    let depot = GameInstance.GetResourceDepot();
    let path: ResRef = SCPIconResolver.AtlasPath(index);
    let text: String = "record: " + idStr;

    text += "\natlas index: " + ToString(index);
    text += "\npart: " + NameToString(part);
    text += "\natlas path valid: " + ToString(ResRef.IsValid(path));
    if IsDefined(depot) {
      text += "\ndepot has atlas: " + ToString(depot.ResourceExists(path));
    }
    return text;
  }

  // The look's "<atlas>:<part>" picture name, read TYPED with the game's getter (test7 measured that
  // IsDefined(TweakDBInterface.GetFlat(..)) can say yes for a flat that does not exist). An iconic copied by another
  // mod ("Items.Preset_Nova_Doom_Doom_IS", Iconic Shops) falls back to its iconic's picture when it has none.
  private static func PartName(idStr: String) -> CName {
    let part: CName = TweakDBInterface.GetCName(TDBID.Create(idStr + ".scpSkinIconPart"), n"");
    if SCPIconResolver.WrongRender(part) {
      return n"";                   // the picker shows the game's own picture instead (ApplyGameIcon)
    }
    if Equals(part, n"") {
      part = SCPIconicCopies.BasePicture(idStr);
    }
    return part;
  }

  // 1.7.5-test6: renders of ours that are known to be wrong, so the look shows the GAME's own picture instead
  // (picker: ApplyGameIcon; inventory: the UIIcon record is pointed at the game's icon in skinchangerplus.yaml).
  // Dying Night (Gary, 5 Nov, prologue Items.Preset_Q001_Lexington "Original" cell): our render puts a grey block
  // over the front of the slide and hides the barrel, the knife sits too far back - on the "pictures still to fix"
  // list since 2 Oct ("Lexington dying_night body over body / barrel tip"). The game's icon
  // (UIIcon.weapon_Preset_Base_Lexington_None__Wilson_Lexington, the one the HUD shows) is right.
  private static func WrongRender(part: CName) -> Bool {
    return Equals(part, n"2000:preset_base_lexington__dying_night");
  }

  // Reads a look's "<atlas number>:<part>" flat, e.g. n"0:pimp1". True only when the whole
  // thing is usable: the flat exists, splits in two, and names an atlas we actually ship.
  //
  // HasCustomIcon used to test IsDefined() on the flat alone while ApplyCustomIcon did all of
  // the above, and the two disagreed on any look with no pinned record (the "(random)" ones):
  // the picker chose a picture cell, the image then failed to load, and the player got an empty
  // box - the Machete's "Kurt (random)" and the Punk Knife's "Knife Default (random)", reported
  // 18 Sep. Both callers now go through this one function, so they cannot drift apart again.
  private static func ReadIconPart(idStr: String, out index: Int32, out part: CName) -> Bool {
    let partName: CName = SCPIconResolver.PartName(idStr);
    let pieces: array<String>;

    index = -1;
    part = n"";
    if Equals(partName, n"") {
      return false;
    }
    pieces = StrSplit(NameToString(partName), ":");
    if ArraySize(pieces) != 2 {
      return false;
    }
    index = StringToInt(pieces[0]);
    part = StringToName(pieces[1]);
    return ResRef.IsValid(SCPIconResolver.AtlasPath(index)) && NotEquals(part, n"");
  }

  // True when a look ships a thumbnail, without touching any widget. The picker uses
  // it to decide between picture cells and plain text cells.
  public static func HasCustomIcon(variantTDBID: TweakDBID) -> Bool {
    let index: Int32;
    let part: CName;
    return SCPIconResolver.ReadIconPart(TDBID.ToStringDEBUG(variantTDBID), index, part);
  }

  // Sets the look's thumbnail on the image. Returns false (image stays hidden) when the
  // look has none or the atlas number is unknown.
  public static func ApplyCustomIcon(variantTDBID: TweakDBID, icon: ref<inkImage>) -> Bool {
    let idStr: String = TDBID.ToStringDEBUG(variantTDBID);
    let index: Int32;
    let part: CName;

    if SCPIconResolver.ReadIconPart(idStr, index, part) {
      icon.SetAtlasResource(SCPIconResolver.AtlasPath(index));
      icon.SetTexturePart(part);
      SCPIconResolver.LogOnce("result: atlas set\n" + SCPIconResolver.Diagnose(idStr, index, part));
      return true;
    }

    // No HudIcon fallback on purpose: it is the same silhouette for every skin of a
    // weapon, so every cell looked identical and told the player nothing.
    return false;
  }
}
