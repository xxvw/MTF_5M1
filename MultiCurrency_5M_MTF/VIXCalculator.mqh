//+------------------------------------------------------------------+
//|                                               VIXCalculator.mqh  |
//|                          US500ベースのVIX（ボラティリティ）計算   |
//+------------------------------------------------------------------+
#property copyright "MultiCurrency 5M MTF EA"
#property link      ""
#property version   "1.00"

//+------------------------------------------------------------------+
//| VIX計算クラス                                                     |
//+------------------------------------------------------------------+
class CVIXCalculator
{
private:
   string            m_symbol;           // US500シンボル
   int               m_period;           // 計算期間
   double            m_vixValue;         // 現在のVIX値
   int               m_vixTrend;         // VIXトレンド（1=上昇, 0=横ばい, -1=下降）
   double            m_prevVixValue;     // 前回のVIX値
   double            m_vixValues[];      // VIX履歴
   int               m_historySize;      // 履歴サイズ
   
   //--- US500関連
   string            m_us500Symbol;      // US500のシンボル名
   bool              m_symbolFound;      // シンボルが見つかったか
   
public:
                     CVIXCalculator(int period = 20);
                    ~CVIXCalculator();
   
   bool              Init();
   void              Update();
   double            GetVIXValue()       { return m_vixValue; }
   int               GetVIXTrend()       { return m_vixTrend; }
   bool              IsFilterPassed(double threshold);
   
private:
   bool              FindUS500Symbol();
   double            CalculateVolatility();
   void              UpdateTrend();
};

//+------------------------------------------------------------------+
//| コンストラクタ                                                    |
//+------------------------------------------------------------------+
CVIXCalculator::CVIXCalculator(int period)
{
   m_period = period;
   m_vixValue = 0;
   m_vixTrend = 0;
   m_prevVixValue = 0;
   m_historySize = 50;
   m_symbolFound = false;
   m_us500Symbol = "";
   
   ArrayResize(m_vixValues, m_historySize);
   ArrayInitialize(m_vixValues, 0);
}

//+------------------------------------------------------------------+
//| デストラクタ                                                      |
//+------------------------------------------------------------------+
CVIXCalculator::~CVIXCalculator()
{
   ArrayFree(m_vixValues);
}

//+------------------------------------------------------------------+
//| 初期化                                                            |
//+------------------------------------------------------------------+
bool CVIXCalculator::Init()
{
   //--- US500シンボルを探す
   if(!FindUS500Symbol())
   {
      Print("Warning: US500 symbol not found. VIX filter will be disabled.");
      return true;  // シンボルが見つからなくても続行
   }
   
   //--- 初期計算
   Update();
   
   return true;
}

//+------------------------------------------------------------------+
//| US500シンボルを探す                                               |
//+------------------------------------------------------------------+
bool CVIXCalculator::FindUS500Symbol()
{
   //--- 一般的なUS500シンボル名のリスト
   string possibleSymbols[] = {
      "US500", "US500.cash", "US500Cash", "SP500", "SP500.cash",
      "SPX500", "US500m", "US500_", "#US500", "US500c"
   };
   
   int totalSymbols = SymbolsTotal(false);
   
   //--- まず完全一致を試す
   for(int i = 0; i < ArraySize(possibleSymbols); i++)
   {
      if(SymbolSelect(possibleSymbols[i], true))
      {
         m_us500Symbol = possibleSymbols[i];
         m_symbolFound = true;
         PrintFormat("VIX Calculator: Found US500 symbol: %s", m_us500Symbol);
         return true;
      }
   }
   
   //--- 部分一致を試す
   for(int i = 0; i < totalSymbols; i++)
   {
      string symbolName = SymbolName(i, false);
      string upperName = symbolName;
      StringToUpper(upperName);
      
      if(StringFind(upperName, "US500") >= 0 || 
         StringFind(upperName, "SP500") >= 0 ||
         StringFind(upperName, "SPX500") >= 0)
      {
         if(SymbolSelect(symbolName, true))
         {
            m_us500Symbol = symbolName;
            m_symbolFound = true;
            PrintFormat("VIX Calculator: Found US500 symbol: %s", m_us500Symbol);
            return true;
         }
      }
   }
   
   return false;
}

//+------------------------------------------------------------------+
//| 更新                                                              |
//+------------------------------------------------------------------+
void CVIXCalculator::Update()
{
   if(!m_symbolFound) return;
   
   m_prevVixValue = m_vixValue;
   m_vixValue = CalculateVolatility();
   
   //--- 履歴の更新
   for(int i = m_historySize - 1; i > 0; i--)
   {
      m_vixValues[i] = m_vixValues[i-1];
   }
   m_vixValues[0] = m_vixValue;
   
   //--- トレンドの更新
   UpdateTrend();
}

//+------------------------------------------------------------------+
//| ボラティリティの計算（VIX相当値）                                 |
//+------------------------------------------------------------------+
double CVIXCalculator::CalculateVolatility()
{
   if(!m_symbolFound) return 0;
   
   //--- 日足ベースの標準偏差を計算（年率換算）
   double closes[];
   ArraySetAsSeries(closes, true);
   
   if(CopyClose(m_us500Symbol, PERIOD_D1, 0, m_period + 1, closes) < m_period + 1)
      return m_vixValue;  // 前回の値を返す
   
   //--- 日次リターンを計算
   double returns[];
   ArrayResize(returns, m_period);
   
   for(int i = 0; i < m_period; i++)
   {
      if(closes[i+1] > 0)
         returns[i] = (closes[i] - closes[i+1]) / closes[i+1] * 100.0;
      else
         returns[i] = 0;
   }
   
   //--- 平均リターン
   double sumReturns = 0;
   for(int i = 0; i < m_period; i++)
   {
      sumReturns += returns[i];
   }
   double avgReturn = sumReturns / m_period;
   
   //--- 標準偏差
   double sumSquares = 0;
   for(int i = 0; i < m_period; i++)
   {
      sumSquares += MathPow(returns[i] - avgReturn, 2);
   }
   double stdDev = MathSqrt(sumSquares / m_period);
   
   //--- 年率換算（√252 ≈ 15.87）
   double annualizedVol = stdDev * 15.87;
   
   return annualizedVol;
}

//+------------------------------------------------------------------+
//| トレンドの更新                                                    |
//+------------------------------------------------------------------+
void CVIXCalculator::UpdateTrend()
{
   if(m_vixValues[m_historySize-1] == 0) return;  // 履歴が不十分
   
   //--- 短期と長期の平均を比較
   double shortAvg = 0, longAvg = 0;
   int shortPeriod = 5;
   int longPeriod = 20;
   
   for(int i = 0; i < shortPeriod; i++)
   {
      shortAvg += m_vixValues[i];
   }
   shortAvg /= shortPeriod;
   
   for(int i = 0; i < longPeriod && i < m_historySize; i++)
   {
      longAvg += m_vixValues[i];
   }
   longAvg /= MathMin(longPeriod, m_historySize);
   
   //--- トレンド判定
   double threshold = 0.5;  // 0.5%以上の差でトレンドと判定
   
   if(shortAvg > longAvg + threshold)
      m_vixTrend = 1;   // 上昇トレンド
   else if(shortAvg < longAvg - threshold)
      m_vixTrend = -1;  // 下降トレンド
   else
      m_vixTrend = 0;   // 横ばい
}

//+------------------------------------------------------------------+
//| フィルター判定                                                    |
//+------------------------------------------------------------------+
bool CVIXCalculator::IsFilterPassed(double threshold)
{
   //--- シンボルが見つからない場合はフィルター無効（常にパス）
   if(!m_symbolFound) return true;
   
   //--- VIX上昇トレンド中は慎重に（フィルター不通過）
   if(m_vixTrend > 0 && m_vixValue > threshold)
      return false;
   
   return true;
}
//+------------------------------------------------------------------+

