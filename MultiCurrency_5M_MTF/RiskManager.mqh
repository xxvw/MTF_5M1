//+------------------------------------------------------------------+
//|                                               RiskManager.mqh    |
//|                  ドローダウンベースリスク調整・ATRフィルター      |
//+------------------------------------------------------------------+
#property copyright "MultiCurrency 5M MTF EA"
#property link      ""
#property version   "1.00"

#include <Trade/PositionInfo.mqh>
#include <Trade/Trade.mqh>
#include <Trade/AccountInfo.mqh>

//+------------------------------------------------------------------+
//| リスクマネージャークラス                                          |
//+------------------------------------------------------------------+
class CRiskManager
{
private:
   double            m_initialBalance;      // 初期残高（EA起動時）
   double            m_peakBalance;         // 最高残高
   double            m_baseRiskPercent;     // 基本リスク%
   int               m_magicNumber;         // マジックナンバー
   
   //--- ドローダウン調整パラメータ
   double            m_ddLevel1;            // DD レベル1（%）
   double            m_ddLevel2;            // DD レベル2（%）
   double            m_ddLevel3;            // DD レベル3（%）
   double            m_riskMultLevel1;      // レベル1時のリスク倍率
   double            m_riskMultLevel2;      // レベル2時のリスク倍率
   double            m_riskMultLevel3;      // レベル3時のリスク倍率
   
   //--- 連敗カウント
   int               m_consecutiveLosses;   // 連敗回数
   int               m_maxConsecLosses;     // 最大連敗（固定ロットに切り替え）
   
   //--- ATRフィルター
   double            m_atrThresholdLow;     // ATR低ボラ閾値
   double            m_atrThresholdHigh;    // ATR高ボラ閾値
   int               m_atrPeriod;           // ATR期間
   
   //--- 夏季フィルター
   bool              m_summerFilterOn;      // 夏季フィルター有効
   int               m_summerStartMonth;    // 夏季開始月
   int               m_summerEndMonth;      // 夏季終了月
   double            m_summerRiskMult;      // 夏季リスク倍率
   
   //--- 保有時間制限
   int               m_maxHoldingMinutes;   // 最大保有時間（分）
   
   CPositionInfo     m_posInfo;
   CTrade            m_trade;
   CAccountInfo      m_account;

public:
                     CRiskManager();
                    ~CRiskManager();
   
   //--- 初期化
   void              Init(int magic, double baseRisk);
   void              SetDDLevels(double level1, double level2, double level3,
                                 double mult1, double mult2, double mult3);
   void              SetATRFilter(int period, double lowThreshold, double highThreshold);
   void              SetSummerFilter(bool enabled, int startMonth, int endMonth, double riskMult);
   void              SetMaxHoldingTime(int minutes);
   void              SetMaxConsecutiveLosses(int maxLosses);
   
   //--- リスク計算
   double            GetAdjustedRiskPercent();
   double            GetCurrentDrawdown();
   bool              IsInSummerPeriod();
   
   //--- フィルター
   bool              CheckATRFilter(string symbol, ENUM_TIMEFRAMES tf);
   double            GetATRValue(string symbol, ENUM_TIMEFRAMES tf);
   bool              ShouldReduceRisk();
   
   //--- ポジション管理
   void              CheckHoldingTimeLimit();
   void              UpdateTradeStats();
   
   //--- ゲッター
   int               GetConsecutiveLosses()  { return m_consecutiveLosses; }
   double            GetPeakBalance()        { return m_peakBalance; }
   bool              IsRecoveryMode()        { return m_consecutiveLosses >= m_maxConsecLosses; }
   
private:
   void              UpdatePeakBalance();
   int               CountRecentLosses();
};

//+------------------------------------------------------------------+
//| コンストラクタ                                                    |
//+------------------------------------------------------------------+
CRiskManager::CRiskManager()
{
   m_initialBalance = 0;
   m_peakBalance = 0;
   m_baseRiskPercent = 1.0;
   m_magicNumber = 0;
   
   m_ddLevel1 = 5.0;
   m_ddLevel2 = 10.0;
   m_ddLevel3 = 15.0;
   m_riskMultLevel1 = 0.75;
   m_riskMultLevel2 = 0.5;
   m_riskMultLevel3 = 0.25;
   
   m_consecutiveLosses = 0;
   m_maxConsecLosses = 5;
   
   m_atrPeriod = 14;
   m_atrThresholdLow = 0.0005;
   m_atrThresholdHigh = 0.005;
   
   m_summerFilterOn = true;
   m_summerStartMonth = 6;
   m_summerEndMonth = 8;
   m_summerRiskMult = 0.5;
   
   m_maxHoldingMinutes = 30;
}

//+------------------------------------------------------------------+
//| デストラクタ                                                      |
//+------------------------------------------------------------------+
CRiskManager::~CRiskManager()
{
}

//+------------------------------------------------------------------+
//| 初期化                                                            |
//+------------------------------------------------------------------+
void CRiskManager::Init(int magic, double baseRisk)
{
   m_magicNumber = magic;
   m_baseRiskPercent = baseRisk;
   m_initialBalance = m_account.Balance();
   m_peakBalance = m_initialBalance;
   
   m_trade.SetExpertMagicNumber(magic);
   
   //--- 連敗回数を履歴から取得
   m_consecutiveLosses = CountRecentLosses();
   
   PrintFormat("RiskManager initialized: Balance=%.2f, BaseRisk=%.2f%%", 
               m_initialBalance, m_baseRiskPercent);
}

//+------------------------------------------------------------------+
//| DDレベル設定                                                      |
//+------------------------------------------------------------------+
void CRiskManager::SetDDLevels(double level1, double level2, double level3,
                                double mult1, double mult2, double mult3)
{
   m_ddLevel1 = level1;
   m_ddLevel2 = level2;
   m_ddLevel3 = level3;
   m_riskMultLevel1 = mult1;
   m_riskMultLevel2 = mult2;
   m_riskMultLevel3 = mult3;
}

//+------------------------------------------------------------------+
//| ATRフィルター設定                                                 |
//+------------------------------------------------------------------+
void CRiskManager::SetATRFilter(int period, double lowThreshold, double highThreshold)
{
   m_atrPeriod = period;
   m_atrThresholdLow = lowThreshold;
   m_atrThresholdHigh = highThreshold;
}

//+------------------------------------------------------------------+
//| 夏季フィルター設定                                                |
//+------------------------------------------------------------------+
void CRiskManager::SetSummerFilter(bool enabled, int startMonth, int endMonth, double riskMult)
{
   m_summerFilterOn = enabled;
   m_summerStartMonth = startMonth;
   m_summerEndMonth = endMonth;
   m_summerRiskMult = riskMult;
}

//+------------------------------------------------------------------+
//| 最大保有時間設定                                                  |
//+------------------------------------------------------------------+
void CRiskManager::SetMaxHoldingTime(int minutes)
{
   m_maxHoldingMinutes = minutes;
}

//+------------------------------------------------------------------+
//| 最大連敗回数設定                                                  |
//+------------------------------------------------------------------+
void CRiskManager::SetMaxConsecutiveLosses(int maxLosses)
{
   m_maxConsecLosses = maxLosses;
}

//+------------------------------------------------------------------+
//| ピーク残高の更新                                                  |
//+------------------------------------------------------------------+
void CRiskManager::UpdatePeakBalance()
{
   double currentBalance = m_account.Balance();
   if(currentBalance > m_peakBalance)
   {
      m_peakBalance = currentBalance;
   }
}

//+------------------------------------------------------------------+
//| 現在のドローダウンを取得（%）                                     |
//+------------------------------------------------------------------+
double CRiskManager::GetCurrentDrawdown()
{
   UpdatePeakBalance();
   
   double currentBalance = m_account.Balance();
   if(m_peakBalance <= 0) return 0;
   
   double dd = (m_peakBalance - currentBalance) / m_peakBalance * 100.0;
   return MathMax(0, dd);
}

//+------------------------------------------------------------------+
//| 調整済みリスク%を取得                                             |
//+------------------------------------------------------------------+
double CRiskManager::GetAdjustedRiskPercent()
{
   double adjustedRisk = m_baseRiskPercent;
   double dd = GetCurrentDrawdown();
   
   //--- ドローダウンベースの調整
   if(dd >= m_ddLevel3)
   {
      adjustedRisk *= m_riskMultLevel3;
      PrintFormat("RiskManager: DD=%.2f%% >= Level3(%.1f%%), Risk reduced to %.2f%%", 
                  dd, m_ddLevel3, adjustedRisk);
   }
   else if(dd >= m_ddLevel2)
   {
      adjustedRisk *= m_riskMultLevel2;
   }
   else if(dd >= m_ddLevel1)
   {
      adjustedRisk *= m_riskMultLevel1;
   }
   
   //--- 連敗による調整
   if(m_consecutiveLosses >= m_maxConsecLosses)
   {
      //--- リカバリーモード：リスクを最小に
      adjustedRisk = m_baseRiskPercent * 0.25;
      PrintFormat("RiskManager: Recovery mode (ConsecLosses=%d), Risk=%.2f%%", 
                  m_consecutiveLosses, adjustedRisk);
   }
   else if(m_consecutiveLosses >= 3)
   {
      //--- 3連敗以上でリスク減少
      adjustedRisk *= 0.5;
   }
   
   //--- 夏季調整
   if(m_summerFilterOn && IsInSummerPeriod())
   {
      adjustedRisk *= m_summerRiskMult;
   }
   
   //--- 最小リスク制限
   adjustedRisk = MathMax(0.1, adjustedRisk);
   
   return adjustedRisk;
}

//+------------------------------------------------------------------+
//| 夏季期間かどうか                                                  |
//+------------------------------------------------------------------+
bool CRiskManager::IsInSummerPeriod()
{
   if(!m_summerFilterOn) return false;
   
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   
   return (dt.mon >= m_summerStartMonth && dt.mon <= m_summerEndMonth);
}

//+------------------------------------------------------------------+
//| ATR値を取得                                                       |
//+------------------------------------------------------------------+
double CRiskManager::GetATRValue(string symbol, ENUM_TIMEFRAMES tf)
{
   double atr[];
   ArraySetAsSeries(atr, true);
   
   int handle = iATR(symbol, tf, m_atrPeriod);
   if(handle == INVALID_HANDLE) return -1;
   
   if(CopyBuffer(handle, 0, 0, 1, atr) < 1)
   {
      IndicatorRelease(handle);
      return -1;
   }
   
   double value = atr[0];
   IndicatorRelease(handle);
   
   return value;
}

//+------------------------------------------------------------------+
//| ATRフィルターチェック                                             |
//+------------------------------------------------------------------+
bool CRiskManager::CheckATRFilter(string symbol, ENUM_TIMEFRAMES tf)
{
   double atr = GetATRValue(symbol, tf);
   if(atr < 0) return true;  // 取得失敗時はパス
   
   //--- 低ボラティリティはスキップ
   if(atr < m_atrThresholdLow)
   {
      return false;
   }
   
   return true;
}

//+------------------------------------------------------------------+
//| リスク削減すべきか                                                |
//+------------------------------------------------------------------+
bool CRiskManager::ShouldReduceRisk()
{
   double dd = GetCurrentDrawdown();
   
   //--- DD 5%以上、または連敗3回以上
   if(dd >= m_ddLevel1 || m_consecutiveLosses >= 3)
      return true;
   
   //--- 夏季
   if(IsInSummerPeriod())
      return true;
   
   return false;
}

//+------------------------------------------------------------------+
//| 保有時間制限チェック                                              |
//+------------------------------------------------------------------+
void CRiskManager::CheckHoldingTimeLimit()
{
   if(m_maxHoldingMinutes <= 0) return;
   
   datetime currentTime = TimeCurrent();
   
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(m_posInfo.SelectByIndex(i))
      {
         if(m_posInfo.Magic() != m_magicNumber) continue;
         
         datetime openTime = m_posInfo.Time();
         int holdingMinutes = (int)((currentTime - openTime) / 60);
         
         if(holdingMinutes >= m_maxHoldingMinutes)
         {
            string symbol = m_posInfo.Symbol();
            ulong ticket = m_posInfo.Ticket();
            double profit = m_posInfo.Profit();
            
            if(m_trade.PositionClose(ticket))
            {
               PrintFormat("[TIME LIMIT] %s closed after %d minutes. Profit=%.2f", 
                           symbol, holdingMinutes, profit);
            }
         }
      }
   }
}

//+------------------------------------------------------------------+
//| 直近の連敗回数を取得                                              |
//+------------------------------------------------------------------+
int CRiskManager::CountRecentLosses()
{
   int losses = 0;
   
   HistorySelect(0, TimeCurrent());
   
   //--- 直近から遡って連敗をカウント
   for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(HistoryDealGetInteger(ticket, DEAL_MAGIC) != m_magicNumber) continue;
      
      ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket, DEAL_ENTRY);
      if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_INOUT) continue;
      
      double profit = HistoryDealGetDouble(ticket, DEAL_PROFIT);
      
      if(profit < 0)
      {
         losses++;
      }
      else if(profit > 0)
      {
         break;  // 勝ちが見つかったら終了
      }
   }
   
   return losses;
}

//+------------------------------------------------------------------+
//| トレード統計の更新                                                |
//+------------------------------------------------------------------+
void CRiskManager::UpdateTradeStats()
{
   m_consecutiveLosses = CountRecentLosses();
   UpdatePeakBalance();
}
//+------------------------------------------------------------------+

