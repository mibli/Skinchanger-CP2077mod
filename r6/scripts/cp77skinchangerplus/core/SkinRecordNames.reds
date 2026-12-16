// 1.7.9-test6 (snowsnarck, Nexus 15 Nov: "Pizdets, Twitch-drop and Krausser/Vanilla Wardens can't have Pimp, Mil or
// Neon skins"): a game record's NAME is not always known while the game runs.
//
// TDBID.ToStringDEBUG only knows a TweakDBID's name when something turned that name into an ID during this session
// (a yaml record of ours, a script literal, a CET console line...). Otherwise it answers "<TDBID:XXXXXXXX:YY>".
// Measured in Gary's own game: SkinChangerPlus.filter.txt has "looks worked out for <TDBID:19606809:18> - 0 looks"
// and "<TDBID:31FB6125:1E> - 0 looks" = Items.Preset_Sword_Sihil and Items.Preset_Knife_Boar_Carver (CRC32 + length
// match), two plain guns with looks of ours that came out with none.
//
// The look list works by name: a gun's family is every record sharing its appearance resource, read as the flat
// "<name>.appearanceResourceName", and a family member's looks are our records named "Items.SCP_<its name>__<look>".
// A member whose name is unknown reads no appearance resource, drops out of the family, and its looks with it. The
// Warden's Pimp / Military / Neon records are only ever $base of our yaml records (which does not make the name
// known), so on a game where nothing else named them they dropped out: Default / Krausser guns had no Pimp, Military or
// Neon looks, and a Pimp Warden spawned from the CET console (which names it) had its own looks but, once it wore the
// Krausser look, it was a Krausser gun again with no way back ("now it acts like the vanilla one").
//
// Fix: every game record that one of our look records is made from is named by that look record
// (Items.SCP_Preset_Warden_Pimp__pimp1 -> Items.Preset_Warden_Pimp, also SCPK_ / SCPN_ / SCPB_ / SCPI_ / SCPJ*_), so an
// unknown name is looked up in a table built from our records' names, keyed by the TweakDBID (CRC32 + length, the
// same 40 bits SCPVanillaWeapons uses). A name the game knows is used exactly as before.

public class SCPRecordNames extends ScriptableService {
  private let m_ids: ref<inkHashMap>;    // 40-bit record key -> SCPLookGroup (key = the record's name)
  private let m_built: Bool;
  private let m_recovered: Int32;

  public static func Get() -> ref<SCPRecordNames> {
    return GameInstance.GetScriptableServiceContainer().GetService(n"SCPRecordNames") as SCPRecordNames;
  }

  // The record's name: the game's answer when it knows it, else the name our look records give it, else the game's
  // "<TDBID:...>" text (as before).
  public static func Of(id: TweakDBID) -> String {
    let name: String = TDBID.ToStringDEBUG(id);
    let self: ref<SCPRecordNames>;
    let found: String;
    if !StrBeginsWith(name, "<") {
      return name;
    }
    self = SCPRecordNames.Get();
    if !IsDefined(self) {
      return name;
    }
    found = self.Find(id);
    return StrLen(found) > 0 ? found : name;
  }

  public static func IsUnknown(name: String) -> Bool {
    return StrBeginsWith(name, "<");
  }

  public func RecoveredCount() -> Int32 {
    return this.m_recovered;
  }

  private func Find(id: TweakDBID) -> String {
    let key: Uint64 = SCPVanillaWeapons.KeyOf(id);
    let node: ref<SCPLookGroup>;
    if !this.m_built {
      this.Build();
    }
    if !this.m_ids.KeyExist(key) {
      return "";
    }
    node = this.m_ids.Get(key) as SCPLookGroup;
    // two names on one 40-bit key: the one whose own ID is this record's ID
    while IsDefined(node) {
      if SCPVanillaWeapons.KeyOf(TDBID.Create(node.key)) == key {
        this.m_recovered += 1;
        return node.key;
      }
      node = node.next;
    }
    return "";
  }

  // Once per session, only the first time an unknown name is met (never on a game where every name is known).
  private func Build() -> Void {
    let seen: ref<SCPStrMap> = SCPStrMap.Create();
    let added: Int32 = 0;
    this.m_ids = new inkHashMap();
    this.m_built = true;
    for record in TweakDBInterface.GetRecords(n"gamedataWeaponItem_Record") {
      if IsDefined(record) {
        let name: String = TDBID.ToStringDEBUG(record.GetID());
        if StrBeginsWith(name, "Items.SCP") {
          let parent: String = SCPInventoryVariants.VanillaIdFor(name);
          if StrBeginsWith(parent, "Items.") && !StrBeginsWith(parent, "Items.SCP") && !IsDefined(seen.Find(parent)) {
            let node: ref<SCPLookGroup> = new SCPLookGroup();
            let key: Uint64 = SCPVanillaWeapons.KeyOf(TDBID.Create(parent));
            seen.Add(parent);
            node.key = parent;
            if this.m_ids.KeyExist(key) {
              node.next = this.m_ids.Get(key) as SCPLookGroup;
              this.m_ids.Remove(key);
            }
            this.m_ids.Insert(key, node);
            added += 1;
          }
        }
      }
    }
    SCPExtras.Log("Record names: a game record's name was unknown, table of " + ToString(added)
      + " game records named by our look records built");
  }
}
