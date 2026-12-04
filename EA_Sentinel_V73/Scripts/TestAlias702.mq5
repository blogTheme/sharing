//+------------------------------------------------------------------+
//| TestAlias702.mq5 — STEP 70.2: bukti tabel alias di EA.           |
//| Input GOLD, GOLD.m, XAUUSD.c, SILVER, SILVER.m, XAUUSD ->        |
//| output harus XAUUSD/XAGUSD (simbol asli broker Monex: .m).       |
//+------------------------------------------------------------------+
#include <SymbolResolver.mqh>

void OnStart()
  {
   Print("TESTALIAS GOLD      -> ", ResolveSymbol("GOLD"));
   Print("TESTALIAS GOLD.m    -> ", ResolveSymbol("GOLD.m"));
   Print("TESTALIAS XAUUSD.c  -> ", ResolveSymbol("XAUUSD.c"));
   Print("TESTALIAS SILVER    -> ", ResolveSymbol("SILVER"));
   Print("TESTALIAS SILVER.m  -> ", ResolveSymbol("SILVER.m"));
   Print("TESTALIAS XAUUSD    -> ", ResolveSymbol("XAUUSD"));
  }
