#[test_only]
module protocol::liquidator_whitelist_test {

  use std::type_name;
  use std::vector;
  use sui::test_scenario::{Self, Scenario};
  use sui::coin;
  use sui::clock::{Self, Clock};
  use sui::event;
  use x_oracle::x_oracle::{Self, XOracle, XOraclePolicyCap};
  use coin_decimals_registry::coin_decimals_registry::{Self, CoinDecimalsRegistry};
  use protocol::borrow;
  use protocol::deposit_collateral;
  use protocol::mint;
  use protocol::liquidate;
  use protocol::version::{Self, Version};
  use protocol::app::{Self, AdminCap, LiquidatorWhitelistAddedEvent, LiquidatorWhitelistRemovedEvent, LiquidatorWhitelistToggledEvent};
  use protocol::app_t::app_init;
  use protocol::open_obligation_t::open_obligation_t;
  use protocol::obligation::{Self, Obligation, ObligationKey};
  use protocol::market::Market;
  use protocol::constants::{usdc_interest_model_params, eth_risk_model_params, eth_interest_model_params};
  use protocol::coin_decimals_registry_t::coin_decimals_registry_init;
  use protocol::interest_model_t::add_interest_model_t;
  use protocol::risk_model_t::add_risk_model_t;
  use protocol::oracle_t;
  use test_coin::eth::ETH;
  use test_coin::usdc::USDC;

  const ADMIN: address = @0xAD;
  const LENDER: address = @0xAA;
  const BORROWER: address = @0xBB;
  const LIQUIDATOR: address = @0xCC;
  const BACKUP_LIQUIDATOR: address = @0xCD;
  const OUTSIDER: address = @0xDD;

  const USDC_DECIMALS: u8 = 9;
  const ETH_DECIMALS: u8 = 9;

  // USDC = $1 and ETH = $1000 at clock 300s. The lender supplies 10_000 USDC; the
  // borrower deposits 1 ETH and borrows 500 USDC. ETH then drops to $600, so the
  // debt ($500) is above the liquidation threshold (1 ETH × $600 × 80% = $480).
  // After one 20% liquidation the position is still liquidatable
  // ($400 debt vs 0.82 ETH × $600 × 80% = $393.6), so a test can liquidate twice.
  fun setup(
    scenario: &mut Scenario,
  ): (Clock, Version, Market, AdminCap, XOracle, XOraclePolicyCap, CoinDecimalsRegistry, Obligation, ObligationKey) {
    let clock = clock::create_for_testing(test_scenario::ctx(scenario));
    let version = version::create_for_testing(test_scenario::ctx(scenario));
    let (market, admin_cap) = app_init(scenario);
    let usdc_interest_params = usdc_interest_model_params();

    let (x_oracle, x_oracle_policy_cap) = oracle_t::init_t(scenario);
    test_scenario::next_tx(scenario, ADMIN);

    clock::set_for_testing(&mut clock, 100 * 1000);
    add_interest_model_t<USDC>(scenario, std::u64::pow(10, 18), 60 * 60 * 24, 30 * 60, &mut market, &admin_cap, &usdc_interest_params, &clock);
    let eth_risk_params = eth_risk_model_params();
    add_risk_model_t<ETH>(scenario, &mut market, &admin_cap, &eth_risk_params);
    let eth_interest_params = eth_interest_model_params();
    add_interest_model_t<ETH>(scenario, std::u64::pow(10, 18), 60 * 60 * 24, 30 * 60, &mut market, &admin_cap, &eth_interest_params, &clock);
    let coin_decimals_registry = coin_decimals_registry_init(scenario);
    coin_decimals_registry::register_decimals_t<USDC>(&mut coin_decimals_registry, USDC_DECIMALS);
    coin_decimals_registry::register_decimals_t<ETH>(&mut coin_decimals_registry, ETH_DECIMALS);

    // lender supplies USDC liquidity
    test_scenario::next_tx(scenario, LENDER);
    clock::set_for_testing(&mut clock, 200 * 1000);
    let usdc_coin = coin::mint_for_testing<USDC>(std::u64::pow(10, USDC_DECIMALS + 4), test_scenario::ctx(scenario));
    let market_coin = mint::mint(&version, &mut market, usdc_coin, &clock, test_scenario::ctx(scenario));
    coin::burn_for_testing(market_coin);

    // borrower deposits 1 ETH collateral
    test_scenario::next_tx(scenario, BORROWER);
    let eth_coin = coin::mint_for_testing<ETH>(std::u64::pow(10, ETH_DECIMALS), test_scenario::ctx(scenario));
    let (obligation, obligation_key) = open_obligation_t(scenario, &version);
    deposit_collateral::deposit_collateral(&version, &mut obligation, &mut market, eth_coin, test_scenario::ctx(scenario));

    clock::set_for_testing(&mut clock, 300 * 1000);
    x_oracle::update_price<USDC>(&mut x_oracle, &clock, oracle_t::calc_scaled_price(1, 0));    // $1
    x_oracle::update_price<ETH>(&mut x_oracle, &clock, oracle_t::calc_scaled_price(1000, 0));  // $1000

    protocol::apm::refresh_apm_state<USDC>(&version, &mut market, &x_oracle, &clock, test_scenario::ctx(scenario));
    protocol::apm::refresh_apm_state<ETH>(&version, &mut market, &x_oracle, &clock, test_scenario::ctx(scenario));

    // borrower borrows 500 USDC ($500 < $700 borrow capacity)
    test_scenario::next_tx(scenario, BORROWER);
    let borrowed = borrow::borrow<USDC>(&version, &mut obligation, &obligation_key, &mut market, &coin_decimals_registry, 500 * std::u64::pow(10, USDC_DECIMALS), &x_oracle, &clock, test_scenario::ctx(scenario));
    coin::burn_for_testing(borrowed);

    // ETH drops to $600: the position becomes liquidatable
    x_oracle::update_price<ETH>(&mut x_oracle, &clock, oracle_t::calc_scaled_price(600, 0));

    (clock, version, market, admin_cap, x_oracle, x_oracle_policy_cap, coin_decimals_registry, obligation, obligation_key)
  }

  fun teardown(
    scenario_value: Scenario,
    clock: Clock,
    version: Version,
    market: Market,
    admin_cap: AdminCap,
    x_oracle: XOracle,
    x_oracle_policy_cap: XOraclePolicyCap,
    coin_decimals_registry: CoinDecimalsRegistry,
    obligation: Obligation,
    obligation_key: ObligationKey,
  ) {
    clock::destroy_for_testing(clock);
    version::destroy_for_testing(version);
    test_scenario::return_shared(x_oracle);
    test_scenario::return_shared(coin_decimals_registry);
    test_scenario::return_shared(market);
    test_scenario::return_shared(obligation);
    test_scenario::return_to_address(ADMIN, admin_cap);
    test_scenario::return_to_address(ADMIN, x_oracle_policy_cap);
    test_scenario::return_to_address(BORROWER, obligation_key);
    test_scenario::end(scenario_value);
  }

  fun end_market_only(scenario_value: Scenario, market: Market, admin_cap: AdminCap) {
    test_scenario::return_shared(market);
    test_scenario::return_to_address(ADMIN, admin_cap);
    test_scenario::end(scenario_value);
  }

  fun add_liquidator(scenario: &mut Scenario, market: &mut Market, admin_cap: &AdminCap, liquidator: address) {
    test_scenario::next_tx(scenario, ADMIN);
    app::add_whitelisted_liquidator(admin_cap, market, liquidator, test_scenario::ctx(scenario));
  }

  fun remove_liquidator(scenario: &mut Scenario, market: &mut Market, admin_cap: &AdminCap, liquidator: address) {
    test_scenario::next_tx(scenario, ADMIN);
    app::remove_whitelisted_liquidator(admin_cap, market, liquidator, test_scenario::ctx(scenario));
  }

  fun set_enabled(scenario: &mut Scenario, market: &mut Market, admin_cap: &AdminCap, enabled: bool) {
    test_scenario::next_tx(scenario, ADMIN);
    app::set_liquidator_whitelist_enabled(admin_cap, market, enabled, test_scenario::ctx(scenario));
  }

  // Liquidates with a 100 USDC coin sent by `liquidator`, then checks that the
  // debt went down by exactly the amount repaid and that collateral came back.
  fun liquidate_as(
    scenario: &mut Scenario,
    liquidator: address,
    version: &Version,
    obligation: &mut Obligation,
    market: &mut Market,
    coin_decimals_registry: &CoinDecimalsRegistry,
    x_oracle: &XOracle,
    clock: &Clock,
  ) {
    test_scenario::next_tx(scenario, liquidator);
    let (debt_before, _) = obligation::debt(obligation, type_name::with_defining_ids<USDC>());
    let repay_amount = 100 * std::u64::pow(10, USDC_DECIMALS);
    let repay_coin = coin::mint_for_testing<USDC>(repay_amount, test_scenario::ctx(scenario));
    let (remain_coin, collateral_coin) = liquidate::liquidate<USDC, ETH>(
      version, obligation, market, repay_coin, coin_decimals_registry, x_oracle, clock, test_scenario::ctx(scenario),
    );

    let repaid = repay_amount - coin::value(&remain_coin);
    let (debt_after, _) = obligation::debt(obligation, type_name::with_defining_ids<USDC>());
    assert!(repaid > 0, 0);
    assert!(debt_before - debt_after == repaid, 1);
    assert!(coin::value(&collateral_coin) > 0, 2);

    coin::burn_for_testing(remain_coin);
    coin::burn_for_testing(collateral_coin);
  }

  // ── Whitelist off ─────────────────────────────────────────────────────────

  #[test]
  fun liquidation_is_permissionless_by_default_test() {
    let scenario_value = test_scenario::begin(ADMIN);
    let scenario = &mut scenario_value;
    let (clock, version, market, admin_cap, x_oracle, x_oracle_policy_cap, coin_decimals_registry, obligation, obligation_key) = setup(scenario);

    assert!(!liquidate::is_liquidator_whitelist_enabled(&market), 0);
    liquidate_as(scenario, OUTSIDER, &version, &mut obligation, &mut market, &coin_decimals_registry, &x_oracle, &clock);

    teardown(scenario_value, clock, version, market, admin_cap, x_oracle, x_oracle_policy_cap, coin_decimals_registry, obligation, obligation_key);
  }

  #[test]
  fun filled_whitelist_does_nothing_until_enabled_test() {
    // Rollout fills the list before turning the whitelist on; that step alone
    // must not lock anyone out.
    let scenario_value = test_scenario::begin(ADMIN);
    let scenario = &mut scenario_value;
    let (clock, version, market, admin_cap, x_oracle, x_oracle_policy_cap, coin_decimals_registry, obligation, obligation_key) = setup(scenario);

    add_liquidator(scenario, &mut market, &admin_cap, LIQUIDATOR);
    liquidate_as(scenario, OUTSIDER, &version, &mut obligation, &mut market, &coin_decimals_registry, &x_oracle, &clock);

    teardown(scenario_value, clock, version, market, admin_cap, x_oracle, x_oracle_policy_cap, coin_decimals_registry, obligation, obligation_key);
  }

  // ── Whitelist on ──────────────────────────────────────────────────────────

  #[test]
  fun whitelisted_liquidator_can_liquidate_test() {
    let scenario_value = test_scenario::begin(ADMIN);
    let scenario = &mut scenario_value;
    let (clock, version, market, admin_cap, x_oracle, x_oracle_policy_cap, coin_decimals_registry, obligation, obligation_key) = setup(scenario);

    add_liquidator(scenario, &mut market, &admin_cap, LIQUIDATOR);
    set_enabled(scenario, &mut market, &admin_cap, true);
    liquidate_as(scenario, LIQUIDATOR, &version, &mut obligation, &mut market, &coin_decimals_registry, &x_oracle, &clock);

    teardown(scenario_value, clock, version, market, admin_cap, x_oracle, x_oracle_policy_cap, coin_decimals_registry, obligation, obligation_key);
  }

  #[test, expected_failure(abort_code = 0x0000602, location = protocol::liquidate)]
  fun non_whitelisted_liquidator_aborts_test() {
    let scenario_value = test_scenario::begin(ADMIN);
    let scenario = &mut scenario_value;
    let (clock, version, market, admin_cap, x_oracle, x_oracle_policy_cap, coin_decimals_registry, obligation, obligation_key) = setup(scenario);

    add_liquidator(scenario, &mut market, &admin_cap, LIQUIDATOR);
    set_enabled(scenario, &mut market, &admin_cap, true);
    liquidate_as(scenario, OUTSIDER, &version, &mut obligation, &mut market, &coin_decimals_registry, &x_oracle, &clock);

    teardown(scenario_value, clock, version, market, admin_cap, x_oracle, x_oracle_policy_cap, coin_decimals_registry, obligation, obligation_key);
  }

  #[test, expected_failure(abort_code = 0x0000602, location = protocol::liquidate)]
  fun removed_liquidator_aborts_test() {
    let scenario_value = test_scenario::begin(ADMIN);
    let scenario = &mut scenario_value;
    let (clock, version, market, admin_cap, x_oracle, x_oracle_policy_cap, coin_decimals_registry, obligation, obligation_key) = setup(scenario);

    add_liquidator(scenario, &mut market, &admin_cap, LIQUIDATOR);
    add_liquidator(scenario, &mut market, &admin_cap, BACKUP_LIQUIDATOR);
    set_enabled(scenario, &mut market, &admin_cap, true);
    remove_liquidator(scenario, &mut market, &admin_cap, LIQUIDATOR);
    liquidate_as(scenario, LIQUIDATOR, &version, &mut obligation, &mut market, &coin_decimals_registry, &x_oracle, &clock);

    teardown(scenario_value, clock, version, market, admin_cap, x_oracle, x_oracle_policy_cap, coin_decimals_registry, obligation, obligation_key);
  }

  #[test, expected_failure(abort_code = 0x0000602, location = protocol::liquidate)]
  fun liquidate_entry_is_gated_test() {
    let scenario_value = test_scenario::begin(ADMIN);
    let scenario = &mut scenario_value;
    let (clock, version, market, admin_cap, x_oracle, x_oracle_policy_cap, coin_decimals_registry, obligation, obligation_key) = setup(scenario);

    add_liquidator(scenario, &mut market, &admin_cap, LIQUIDATOR);
    set_enabled(scenario, &mut market, &admin_cap, true);

    test_scenario::next_tx(scenario, OUTSIDER);
    let repay_coin = coin::mint_for_testing<USDC>(100 * std::u64::pow(10, USDC_DECIMALS), test_scenario::ctx(scenario));
    liquidate::liquidate_entry<USDC, ETH>(
      &version, &mut obligation, &mut market, repay_coin, &coin_decimals_registry, &x_oracle, &clock, test_scenario::ctx(scenario),
    );

    teardown(scenario_value, clock, version, market, admin_cap, x_oracle, x_oracle_policy_cap, coin_decimals_registry, obligation, obligation_key);
  }

  #[test]
  fun turning_whitelist_off_reopens_liquidation_test() {
    // Turning the whitelist off lets anyone liquidate again. The list is kept,
    // so turning it back on needs no re-adding.
    let scenario_value = test_scenario::begin(ADMIN);
    let scenario = &mut scenario_value;
    let (clock, version, market, admin_cap, x_oracle, x_oracle_policy_cap, coin_decimals_registry, obligation, obligation_key) = setup(scenario);

    add_liquidator(scenario, &mut market, &admin_cap, LIQUIDATOR);
    set_enabled(scenario, &mut market, &admin_cap, true);
    set_enabled(scenario, &mut market, &admin_cap, false);
    liquidate_as(scenario, OUTSIDER, &version, &mut obligation, &mut market, &coin_decimals_registry, &x_oracle, &clock);

    set_enabled(scenario, &mut market, &admin_cap, true);
    assert!(liquidate::is_liquidator_allowed(&market, LIQUIDATOR), 0);
    assert!(!liquidate::is_liquidator_allowed(&market, OUTSIDER), 1);
    liquidate_as(scenario, LIQUIDATOR, &version, &mut obligation, &mut market, &coin_decimals_registry, &x_oracle, &clock);

    teardown(scenario_value, clock, version, market, admin_cap, x_oracle, x_oracle_policy_cap, coin_decimals_registry, obligation, obligation_key);
  }

  #[test, expected_failure(abort_code = 0x0000101, location = protocol::market)]
  fun whitelisted_liquidator_is_still_blocked_by_freeze_test() {
    let scenario_value = test_scenario::begin(ADMIN);
    let scenario = &mut scenario_value;
    let (clock, version, market, admin_cap, x_oracle, x_oracle_policy_cap, coin_decimals_registry, obligation, obligation_key) = setup(scenario);

    add_liquidator(scenario, &mut market, &admin_cap, LIQUIDATOR);
    set_enabled(scenario, &mut market, &admin_cap, true);
    test_scenario::next_tx(scenario, ADMIN);
    app::add_pause_authority_registry(&admin_cap, &mut market, ADMIN, test_scenario::ctx(scenario));
    test_scenario::next_tx(scenario, ADMIN);
    app::freeze_protocol(&version, &mut market, test_scenario::ctx(scenario));

    liquidate_as(scenario, LIQUIDATOR, &version, &mut obligation, &mut market, &coin_decimals_registry, &x_oracle, &clock);

    teardown(scenario_value, clock, version, market, admin_cap, x_oracle, x_oracle_policy_cap, coin_decimals_registry, obligation, obligation_key);
  }

  // ── Admin guards ──────────────────────────────────────────────────────────

  #[test, expected_failure(abort_code = 0x0000903, location = protocol::app)]
  fun enabling_without_whitelist_aborts_test() {
    let scenario_value = test_scenario::begin(ADMIN);
    let scenario = &mut scenario_value;
    let (market, admin_cap) = app_init(scenario);

    set_enabled(scenario, &mut market, &admin_cap, true);

    end_market_only(scenario_value, market, admin_cap);
  }

  #[test, expected_failure(abort_code = 0x0000903, location = protocol::app)]
  fun enabling_with_empty_whitelist_aborts_test() {
    let scenario_value = test_scenario::begin(ADMIN);
    let scenario = &mut scenario_value;
    let (market, admin_cap) = app_init(scenario);

    // removing the last address is fine while the whitelist is off
    add_liquidator(scenario, &mut market, &admin_cap, LIQUIDATOR);
    remove_liquidator(scenario, &mut market, &admin_cap, LIQUIDATOR);
    set_enabled(scenario, &mut market, &admin_cap, true);

    end_market_only(scenario_value, market, admin_cap);
  }

  #[test, expected_failure(abort_code = 0x0000903, location = protocol::app)]
  fun removing_last_liquidator_while_enabled_aborts_test() {
    let scenario_value = test_scenario::begin(ADMIN);
    let scenario = &mut scenario_value;
    let (market, admin_cap) = app_init(scenario);

    add_liquidator(scenario, &mut market, &admin_cap, LIQUIDATOR);
    set_enabled(scenario, &mut market, &admin_cap, true);
    remove_liquidator(scenario, &mut market, &admin_cap, LIQUIDATOR);

    end_market_only(scenario_value, market, admin_cap);
  }

  #[test, expected_failure(abort_code = 0, location = sui::vec_set)]
  fun adding_duplicate_liquidator_aborts_test() {
    let scenario_value = test_scenario::begin(ADMIN);
    let scenario = &mut scenario_value;
    let (market, admin_cap) = app_init(scenario);

    add_liquidator(scenario, &mut market, &admin_cap, LIQUIDATOR);
    add_liquidator(scenario, &mut market, &admin_cap, LIQUIDATOR);

    end_market_only(scenario_value, market, admin_cap);
  }

  #[test, expected_failure(abort_code = 1, location = sui::vec_set)]
  fun removing_unknown_liquidator_aborts_test() {
    let scenario_value = test_scenario::begin(ADMIN);
    let scenario = &mut scenario_value;
    let (market, admin_cap) = app_init(scenario);

    add_liquidator(scenario, &mut market, &admin_cap, LIQUIDATOR);
    remove_liquidator(scenario, &mut market, &admin_cap, OUTSIDER);

    end_market_only(scenario_value, market, admin_cap);
  }

  // ── Views and events ──────────────────────────────────────────────────────

  #[test]
  fun liquidator_whitelist_views_test() {
    let scenario_value = test_scenario::begin(ADMIN);
    let scenario = &mut scenario_value;
    let (market, admin_cap) = app_init(scenario);

    // switch unset: everyone is allowed
    assert!(!liquidate::is_liquidator_whitelist_enabled(&market), 0);
    assert!(liquidate::is_liquidator_allowed(&market, OUTSIDER), 1);

    // list filled, switch still off: everyone is allowed
    add_liquidator(scenario, &mut market, &admin_cap, LIQUIDATOR);
    assert!(!liquidate::is_liquidator_whitelist_enabled(&market), 2);
    assert!(liquidate::is_liquidator_allowed(&market, OUTSIDER), 3);

    // switch on: only listed addresses
    set_enabled(scenario, &mut market, &admin_cap, true);
    assert!(liquidate::is_liquidator_whitelist_enabled(&market), 4);
    assert!(liquidate::is_liquidator_allowed(&market, LIQUIDATOR), 5);
    assert!(!liquidate::is_liquidator_allowed(&market, OUTSIDER), 6);

    // switch off: everyone is allowed again
    set_enabled(scenario, &mut market, &admin_cap, false);
    assert!(!liquidate::is_liquidator_whitelist_enabled(&market), 7);
    assert!(liquidate::is_liquidator_allowed(&market, OUTSIDER), 8);

    end_market_only(scenario_value, market, admin_cap);
  }

  #[test]
  fun liquidator_whitelist_admin_events_test() {
    let scenario_value = test_scenario::begin(ADMIN);
    let scenario = &mut scenario_value;
    let (market, admin_cap) = app_init(scenario);

    test_scenario::next_tx(scenario, ADMIN);
    app::add_whitelisted_liquidator(&admin_cap, &mut market, LIQUIDATOR, test_scenario::ctx(scenario));
    app::add_whitelisted_liquidator(&admin_cap, &mut market, BACKUP_LIQUIDATOR, test_scenario::ctx(scenario));
    app::set_liquidator_whitelist_enabled(&admin_cap, &mut market, true, test_scenario::ctx(scenario));
    app::remove_whitelisted_liquidator(&admin_cap, &mut market, BACKUP_LIQUIDATOR, test_scenario::ctx(scenario));
    app::set_liquidator_whitelist_enabled(&admin_cap, &mut market, false, test_scenario::ctx(scenario));

    assert!(vector::length(&event::events_by_type<LiquidatorWhitelistAddedEvent>()) == 2, 0);
    assert!(vector::length(&event::events_by_type<LiquidatorWhitelistRemovedEvent>()) == 1, 1);
    assert!(vector::length(&event::events_by_type<LiquidatorWhitelistToggledEvent>()) == 2, 2);

    end_market_only(scenario_value, market, admin_cap);
  }
}
