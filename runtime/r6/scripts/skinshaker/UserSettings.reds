// The configuration is independent of per-save cosmetic preferences.
// Use compact selectors instead of arbitrary conflicting menu bindings.
enum SSKeyboardPickerKey {
  V = 0,
  T = 1,
  F6 = 2,
  F7 = 3,
  F8 = 4,
  Disabled = 5
}

enum SSControllerPickerKey {
  RightStick = 0,
  X = 1,
  Disabled = 2
}

enum SSReassemblyAnimation {
  Instant = 0,
  Normal = 1,
  FirstEquip = 2
}

public class SSUserSettings extends IScriptable {
  @runtimeProperty("ModSettings.mod", "Skin Shaker")
  @runtimeProperty("ModSettings.displayName", "Keyboard picker shortcut")
  @runtimeProperty("ModSettings.description", "Open the appearance picker while focusing a supported equipped item.")
  public let keyboardPicker: SSKeyboardPickerKey = SSKeyboardPickerKey.V;

  @runtimeProperty("ModSettings.mod", "Skin Shaker")
  @runtimeProperty("ModSettings.displayName", "Controller picker shortcut")
  @runtimeProperty("ModSettings.description", "Right stick press is recommended. X / Square overrides select only on eligible equipped items.")
  @runtimeProperty("ModSettings.displayValues.RightStick", "Right stick (R3)")
  @runtimeProperty("ModSettings.displayValues.X", "X / Square")
  public let controllerPicker: SSControllerPickerKey = SSControllerPickerKey.RightStick;

  @runtimeProperty("ModSettings.mod", "Skin Shaker")
  @runtimeProperty("ModSettings.displayName", "Show SKIN buttons")
  @runtimeProperty("ModSettings.description", "Show tabs beside supported equipped weapons and scopes. Keyboard and controller shortcuts remain available when hidden.")
  public let showSkinButtons: Bool = true;

  @runtimeProperty("ModSettings.mod", "Skin Shaker")
  @runtimeProperty("ModSettings.displayName", "Reassembly animation")
  @runtimeProperty("ModSettings.description", "Choose the draw animation after an intentional weapon appearance change.")
  @runtimeProperty("ModSettings.displayValues.FirstEquip", "First equip")
  public let reassemblyAnimation: SSReassemblyAnimation = SSReassemblyAnimation.Instant;

  @runtimeProperty("ModSettings.mod", "Skin Shaker")
  @runtimeProperty("ModSettings.displayName", "Debug logging")
  @runtimeProperty("ModSettings.description", "Enable all Skin Shaker debug log categories in the CET log.")
  public let debugLogging: Bool = false;

  public func KeyboardKey() -> EInputKey {
    switch this.keyboardPicker {
      case SSKeyboardPickerKey.T: return EInputKey.IK_T;
      case SSKeyboardPickerKey.F6: return EInputKey.IK_F6;
      case SSKeyboardPickerKey.F7: return EInputKey.IK_F7;
      case SSKeyboardPickerKey.F8: return EInputKey.IK_F8;
      case SSKeyboardPickerKey.Disabled: return EInputKey.IK_None;
    };
    return EInputKey.IK_V;
  }

  public func ControllerKey() -> EInputKey {
    switch this.controllerPicker {
      case SSControllerPickerKey.X: return EInputKey.IK_Pad_X_SQUARE;
      case SSControllerPickerKey.Disabled: return EInputKey.IK_None;
    };
    return EInputKey.IK_Pad_RightThumb;
  }

  public func AnimationMode() -> String {
    switch this.reassemblyAnimation {
      case SSReassemblyAnimation.Normal: return "normal";
      case SSReassemblyAnimation.FirstEquip: return "first_equip";
    };
    return "instant";
  }
}

// Mod Settings is optional: without its module, the defaults and existing
// console overrides continue to work without a missing-class error.
@if(ModuleExists("ModSettingsModule"))
public func SSRegisterUserSettings(settings: ref<SSUserSettings>) -> Bool {
  ModSettings.RegisterListenerToClass(settings);
  return true;
}

@if(!ModuleExists("ModSettingsModule"))
public func SSRegisterUserSettings(settings: ref<SSUserSettings>) -> Bool {
  return false;
}

@if(ModuleExists("ModSettingsModule"))
public func SSUnregisterUserSettings(settings: ref<SSUserSettings>) -> Void {
  ModSettings.UnregisterListenerToClass(settings);
}

@if(!ModuleExists("ModSettingsModule"))
public func SSUnregisterUserSettings(settings: ref<SSUserSettings>) -> Void {}
