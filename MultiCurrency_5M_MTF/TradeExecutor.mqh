//+------------------------------------------------------------------+
//|                                               TradeExecutor.mqh  |
//|                          ポジション管理・エントリー・決済ロジック |
//+------------------------------------------------------------------+
#property copyright "MultiCurrency 5M MTF EA"
#property link      ""
#property version   "1.00"

#include <Trade/Trade.mqh>
#include <Trade/PositionInfo.mqh>
#include <Trade/SymbolInfo.mqh>

//+------------------------------------------------------------------+
//| トレード実行クラス                                                |
//+------------------------------------------------------------------+
class CTradeExecutor
{
private:
   int               m_magicNumber;      // マジックナンバー
   double            m_lotSize;          // ロットサイズ
   double            m_riskReward;       // リスクリワード比率
   int               m_trailingStart;    // トレーリング開始（pips）
   int               m_trailingStep;     // トレーリングステップ（pips）
   int               m_maxSpread;        // 最大スプレッド
   
   CTrade            m_trade;
   CPositionInfo     m_position;
   CSymbolInfo       m_symbolInfo;

public:
                     CTradeExecutor(int magic, double lot, double rr, int trailStart, int trailStep, int maxSpread);
                    ~CTradeExecutor();
   
   bool              OpenPosition(string symbol, int direction, double lot, double sl, double tp);
   bool              ClosePosition(string symbol);
   bool              CloseAllPositions();
   bool              HasPosition(string symbol);
   int               GetPositionCount();
   void              ManageTrailingStop();
   
   //--- 統計
   int               GetTotalTrades();
   double            GetWinRate();
   double            GetProfitFactor();
   double            GetTotalProfit();
   double            GetTodayProfit();
   
private:
   double            NormalizePrice(string symbol, double price);
   double            NormalizeLot(string symbol, double lot);
   bool              CheckSpread(string symbol);
};

//+------------------------------------------------------------------+
//| コンストラクタ                                                    |
//+------------------------------------------------------------------+
CTradeExecutor::CTradeExecutor(int magic, double lot, double rr, int trailStart, int trailStep, int maxSpread)
{
   m_magicNumber = magic;
   m_lotSize = lot;
   m_riskReward = rr;
   m_trailingStart = trailStart;
   m_trailingStep = trailStep;
   m_maxSpread = maxSpread;
   
   m_trade.SetExpertMagicNumber(magic);
   m_trade.SetDeviationInPoints(10);
   m_trade.SetTypeFilling(ORDER_FILLING_IOC);
}

//+------------------------------------------------------------------+
//| デストラクタ                                                      |
//+------------------------------------------------------------------+
CTradeExecutor::~CTradeExecutor()
{
}

//+------------------------------------------------------------------+
//| ポジションのオープン                                              |
//+------------------------------------------------------------------+
bool CTradeExecutor::OpenPosition(string symbol, int direction, double lot, double sl, double tp)
{
   if(!CheckSpread(symbol))
   {
      PrintFormat("[TRADE] %s: Spread too wide, skipping entry", symbol);
      return false;
   }
   
   m_symbolInfo.Name(symbol);
   m_symbolInfo.RefreshRates();
   
   double normalizedLot = NormalizeLot(symbol, lot);
   double normalizedSL = NormalizePrice(symbol, sl);
   double normalizedTP = NormalizePrice(symbol, tp);
   
   bool result = false;
   
   if(direction > 0)
   {
      //--- Buy
      double price = m_symbolInfo.Ask();
      result = m_trade.Buy(normalizedLot, symbol, price, normalizedSL, normalizedTP, "MC5M_MTF");
   }
   else if(direction < 0)
   {
      //--- Sell
      double price = m_symbolInfo.Bid();
      result = m_trade.Sell(normalizedLot, symbol, price, normalizedSL, normalizedTP, "MC5M_MTF");
   }
   
   if(result)
   {
      PrintFormat("[TRADE] %s: %s opened, Lot=%.2f, SL=%.5f, TP=%.5f",
                  symbol, (direction > 0 ? "BUY" : "SELL"), normalizedLot, normalizedSL, normalizedTP);
   }
   else
   {
      PrintFormat("[TRADE ERROR] %s: Failed to open position. Error=%d", symbol, GetLastError());
   }
   
   return result;
}

//+------------------------------------------------------------------+
//| ポジションのクローズ                                              |
//+------------------------------------------------------------------+
bool CTradeExecutor::ClosePosition(string symbol)
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(m_position.SelectByIndex(i))
      {
         if(m_position.Symbol() == symbol && m_position.Magic() == m_magicNumber)
         {
            ulong ticket = m_position.Ticket();
            if(m_trade.PositionClose(ticket))
            {
               PrintFormat("[TRADE] %s: Position closed", symbol);
               return true;
            }
         }
      }
   }
   return false;
}

//+------------------------------------------------------------------+
//| 全ポジションのクローズ                                            |
//+------------------------------------------------------------------+
bool CTradeExecutor::CloseAllPositions()
{
   bool allClosed = true;
   
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(m_position.SelectByIndex(i))
      {
         if(m_position.Magic() == m_magicNumber)
         {
            ulong ticket = m_position.Ticket();
            if(!m_trade.PositionClose(ticket))
               allClosed = false;
         }
      }
   }
   
   return allClosed;
}

//+------------------------------------------------------------------+
//| ポジションを持っているかチェック                                  |
//+------------------------------------------------------------------+
bool CTradeExecutor::HasPosition(string symbol)
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(m_position.SelectByIndex(i))
      {
         if(m_position.Symbol() == symbol && m_position.Magic() == m_magicNumber)
            return true;
      }
   }
   return false;
}

//+------------------------------------------------------------------+
//| ポジション数を取得                                                |
//+------------------------------------------------------------------+
int CTradeExecutor::GetPositionCount()
{
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(m_position.SelectByIndex(i))
      {
         if(m_position.Magic() == m_magicNumber)
            count++;
      }
   }
   return count;
}

//+------------------------------------------------------------------+
//| トレーリングストップの管理                                        |
//+------------------------------------------------------------------+
void CTradeExecutor::ManageTrailingStop()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(m_position.SelectByIndex(i))
      {
         if(m_position.Magic() != m_magicNumber) continue;
         
         string symbol = m_position.Symbol();
         m_symbolInfo.Name(symbol);
         m_symbolInfo.RefreshRates();
         
         double point = m_symbolInfo.Point();
         double currentSL = m_position.StopLoss();
         double openPrice = m_position.PriceOpen();
         double currentPrice = (m_position.PositionType() == POSITION_TYPE_BUY) 
                               ? m_symbolInfo.Bid() : m_symbolInfo.Ask();
         
         double trailStartDistance = m_trailingStart * point * 10;  // pipsをポイントに変換
         double trailStepDistance = m_trailingStep * point * 10;
         
         if(m_position.PositionType() == POSITION_TYPE_BUY)
         {
            //--- Buyポジション
            double profit = currentPrice - openPrice;
            
            if(profit >= trailStartDistance)
            {
               double newSL = currentPrice - trailStepDistance;
               newSL = NormalizePrice(symbol, newSL);
               
               if(newSL > currentSL + point)
               {
                  m_trade.PositionModify(m_position.Ticket(), newSL, m_position.TakeProfit());
               }
            }
         }
         else
         {
            //--- Sellポジション
            double profit = openPrice - currentPrice;
            
            if(profit >= trailStartDistance)
            {
               double newSL = currentPrice + trailStepDistance;
               newSL = NormalizePrice(symbol, newSL);
               
               if(currentSL == 0 || newSL < currentSL - point)
               {
                  m_trade.PositionModify(m_position.Ticket(), newSL, m_position.TakeProfit());
               }
            }
         }
      }
   }
}

//+------------------------------------------------------------------+
//| 価格の正規化                                                      |
//+------------------------------------------------------------------+
double CTradeExecutor::NormalizePrice(string symbol, double price)
{
   int digits = (int)SymbolInfoInteger(symbol, SYMBOL_DIGITS);
   return NormalizeDouble(price, digits);
}

//+------------------------------------------------------------------+
//| ロットの正規化                                                    |
//+------------------------------------------------------------------+
double CTradeExecutor::NormalizeLot(string symbol, double lot)
{
   double minLot = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MIN);
   double maxLot = SymbolInfoDouble(symbol, SYMBOL_VOLUME_MAX);
   double lotStep = SymbolInfoDouble(symbol, SYMBOL_VOLUME_STEP);
   
   lot = MathMax(minLot, lot);
   lot = MathMin(maxLot, lot);
   lot = MathFloor(lot / lotStep) * lotStep;
   
   return NormalizeDouble(lot, 2);
}

//+------------------------------------------------------------------+
//| スプレッドチェック                                                |
//+------------------------------------------------------------------+
bool CTradeExecutor::CheckSpread(string symbol)
{
   long spread = SymbolInfoInteger(symbol, SYMBOL_SPREAD);
   return (spread <= m_maxSpread);
}

//+------------------------------------------------------------------+
//| 総トレード数を取得                                                |
//+------------------------------------------------------------------+
int CTradeExecutor::GetTotalTrades()
{
   int count = 0;
   
   //--- 履歴を選択
   HistorySelect(0, TimeCurrent());
   
   for(int i = 0; i < HistoryDealsTotal(); i++)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(HistoryDealGetInteger(ticket, DEAL_MAGIC) == m_magicNumber)
      {
         ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket, DEAL_ENTRY);
         if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT)
            count++;
      }
   }
   
   return count;
}

//+------------------------------------------------------------------+
//| 勝率を取得                                                        |
//+------------------------------------------------------------------+
double CTradeExecutor::GetWinRate()
{
   int wins = 0;
   int total = 0;
   
   HistorySelect(0, TimeCurrent());
   
   for(int i = 0; i < HistoryDealsTotal(); i++)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(HistoryDealGetInteger(ticket, DEAL_MAGIC) == m_magicNumber)
      {
         ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket, DEAL_ENTRY);
         if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT)
         {
            total++;
            double profit = HistoryDealGetDouble(ticket, DEAL_PROFIT);
            if(profit > 0) wins++;
         }
      }
   }
   
   if(total == 0) return 0;
   return (double)wins / total * 100.0;
}

//+------------------------------------------------------------------+
//| プロフィットファクターを取得                                      |
//+------------------------------------------------------------------+
double CTradeExecutor::GetProfitFactor()
{
   double grossProfit = 0;
   double grossLoss = 0;
   
   HistorySelect(0, TimeCurrent());
   
   for(int i = 0; i < HistoryDealsTotal(); i++)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(HistoryDealGetInteger(ticket, DEAL_MAGIC) == m_magicNumber)
      {
         ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket, DEAL_ENTRY);
         if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT)
         {
            double profit = HistoryDealGetDouble(ticket, DEAL_PROFIT);
            if(profit > 0)
               grossProfit += profit;
            else
               grossLoss += MathAbs(profit);
         }
      }
   }
   
   if(grossLoss == 0) return grossProfit > 0 ? 999.99 : 0;
   return grossProfit / grossLoss;
}

//+------------------------------------------------------------------+
//| 総利益を取得                                                      |
//+------------------------------------------------------------------+
double CTradeExecutor::GetTotalProfit()
{
   double total = 0;
   
   HistorySelect(0, TimeCurrent());
   
   for(int i = 0; i < HistoryDealsTotal(); i++)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(HistoryDealGetInteger(ticket, DEAL_MAGIC) == m_magicNumber)
      {
         ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket, DEAL_ENTRY);
         if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT)
         {
            total += HistoryDealGetDouble(ticket, DEAL_PROFIT);
         }
      }
   }
   
   return total;
}

//+------------------------------------------------------------------+
//| 本日の利益を取得                                                  |
//+------------------------------------------------------------------+
double CTradeExecutor::GetTodayProfit()
{
   double total = 0;
   
   MqlDateTime today;
   TimeToStruct(TimeCurrent(), today);
   today.hour = 0;
   today.min = 0;
   today.sec = 0;
   datetime todayStart = StructToTime(today);
   
   HistorySelect(todayStart, TimeCurrent());
   
   for(int i = 0; i < HistoryDealsTotal(); i++)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(HistoryDealGetInteger(ticket, DEAL_MAGIC) == m_magicNumber)
      {
         ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket, DEAL_ENTRY);
         if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_INOUT)
         {
            total += HistoryDealGetDouble(ticket, DEAL_PROFIT);
         }
      }
   }
   
   return total;
}
//+------------------------------------------------------------------+

