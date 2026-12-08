module protocol::market_dynamic_keys {
  use std::type_name::TypeName;

  struct BorrowFeeKey has copy, store, drop {
    type: TypeName
  }

  struct BorrowFeeRecipientKey has copy, store, drop {
  }

  struct SupplyLimitKey has copy, store, drop {
    type: TypeName
  }

  struct MinCollateralAmountKey has copy, store, drop {
    type: TypeName
  }  

  struct BorrowLimitKey has copy, store, drop {
    type: TypeName
  } 

  struct IsolatedAssetKey has copy, store, drop {
    type: TypeName
  }  

  struct MinPriceHistoryKey has copy, store, drop {
    type: TypeName
  }  

  struct ApmThresholdKey has copy, store, drop {
    type: TypeName
  }

  struct PauseAuthorityRegistryKey has copy, store, drop { }

  struct ForcedDeleverageAuthorityRegistryKey has copy, store, drop { }

  struct BalanceMigrationAuthorityRegistryKey has copy, store, drop { }

  /// Addresses allowed to liquidate while the liquidator whitelist is on.
  struct LiquidatorWhitelistKey has copy, store, drop { }

  /// Whether the liquidator whitelist is on. An unset key means off.
  struct LiquidatorWhitelistEnabledKey has copy, store, drop { }

  public fun borrow_fee_key(type: TypeName): BorrowFeeKey {
    BorrowFeeKey{ type }
  }

  /// This key is no longer used, but we keep it for backward compatibility
  public fun borrow_fee_recipient_key(): BorrowFeeRecipientKey {
    BorrowFeeRecipientKey { }
  }

  public fun supply_limit_key(type: TypeName): SupplyLimitKey {
    SupplyLimitKey { type }
  }

  public fun min_collateral_amount_key(type: TypeName): MinCollateralAmountKey {
    MinCollateralAmountKey { type }
  }

  public fun isolated_asset_key(type: TypeName): IsolatedAssetKey {
    IsolatedAssetKey { type }
  }

  public fun borrow_limit_key(type: TypeName): BorrowLimitKey {
    BorrowLimitKey { type }
  }

  public fun min_price_history_key(type: TypeName): MinPriceHistoryKey {
    MinPriceHistoryKey { type }
  }

  public fun apm_threshold_key(type: TypeName): ApmThresholdKey {
    ApmThresholdKey { type }
  }

  public fun pause_authority_registry_key(): PauseAuthorityRegistryKey {
    PauseAuthorityRegistryKey{ }
  }

  public fun forced_deleverage_authority_registry_key(): ForcedDeleverageAuthorityRegistryKey {
    ForcedDeleverageAuthorityRegistryKey{ }
  }

  public fun balance_migration_authority_registry_key(): BalanceMigrationAuthorityRegistryKey {
    BalanceMigrationAuthorityRegistryKey{ }
  }

  public fun liquidator_whitelist_key(): LiquidatorWhitelistKey {
    LiquidatorWhitelistKey { }
  }

  public fun liquidator_whitelist_enabled_key(): LiquidatorWhitelistEnabledKey {
    LiquidatorWhitelistEnabledKey { }
  }
}
