//+------------------------------------------------------------------+
//|                                            CurrencyStrength.mqh  |
//|                              8通貨の相対強度（通貨強弱Index）計算 |
//+------------------------------------------------------------------+
#property copyright "MultiCurrency 5M MTF EA"
#property link      ""
#property version   "1.00"

//+------------------------------------------------------------------+
//| 通貨強弱情報構造体                                                |
//+------------------------------------------------------------------+
struct CurrencyData
{
   string            name;           // 通貨名
   double            strength;       // 現在の強度
   double            prevStrength;   // 前回の強度
   double            momentum;       // 変化速度
};

//+------------------------------------------------------------------+
//| 通貨強弱計算クラス                                                |
//+------------------------------------------------------------------+
class CCurrencyStrength
{
private:
   int               m_period;          // 計算期間
   CurrencyData      m_currencies[8];   // 8通貨のデータ
   
   //--- 計算用ペアマトリックス
   string            m_pairs[28];       // 28ペア（8C2）
   bool              m_pairsValid[28];  // ペアの有効性
   
public:
                     CCurrencyStrength(int period = 14);
                    ~CCurrencyStrength();
   
   bool              Init();
   void              Update();
   double            GetStrength(string currency);
   double            GetMomentum(string currency);
   void              GetSortedCurrencies(string &currencies[], double &strengths[]);
   bool              IsStrongVsWeak(string baseCurrency, string quoteCurrency, double minDiff);
   
private:
   int               FindCurrencyIndex(string currency);
   void              InitializePairs();
   double            GetPairChange(string symbol);
   void              CalculateStrengths();
   void              NormalizeStrengths();
};

//+------------------------------------------------------------------+
//| コンストラクタ                                                    |
//+------------------------------------------------------------------+
CCurrencyStrength::CCurrencyStrength(int period)
{
   m_period = period;
   
   //--- 8通貨の初期化
   string currencies[8] = {"USD", "EUR", "GBP", "JPY", "AUD", "CAD", "NZD", "CHF"};
   for(int i = 0; i < 8; i++)
   {
      m_currencies[i].name = currencies[i];
      m_currencies[i].strength = 0;
      m_currencies[i].prevStrength = 0;
      m_currencies[i].momentum = 0;
   }
}

//+------------------------------------------------------------------+
//| デストラクタ                                                      |
//+------------------------------------------------------------------+
CCurrencyStrength::~CCurrencyStrength()
{
}

//+------------------------------------------------------------------+
//| 初期化                                                            |
//+------------------------------------------------------------------+
bool CCurrencyStrength::Init()
{
   InitializePairs();
   Update();
   return true;
}

//+------------------------------------------------------------------+
//| ペアマトリックスの初期化                                          |
//+------------------------------------------------------------------+
void CCurrencyStrength::InitializePairs()
{
   //--- 28ペアの定義（8通貨の全組み合わせ）
   string allPairs[28] = {
      "EURUSD", "GBPUSD", "AUDUSD", "NZDUSD", "USDCAD", "USDCHF", "USDJPY",
      "EURGBP", "EURAUD", "EURNZD", "EURCAD", "EURCHF", "EURJPY",
      "GBPAUD", "GBPNZD", "GBPCAD", "GBPCHF", "GBPJPY",
      "AUDNZD", "AUDCAD", "AUDCHF", "AUDJPY",
      "NZDCAD", "NZDCHF", "NZDJPY",
      "CADCHF", "CADJPY",
      "CHFJPY"
   };
   
   ArrayCopy(m_pairs, allPairs);
   
   //--- 各ペアの有効性チェック
   for(int i = 0; i < 28; i++)
   {
      m_pairsValid[i] = SymbolSelect(m_pairs[i], true);
      if(!m_pairsValid[i])
      {
         //--- サフィックス付きのシンボルを試す
         string suffixes[] = {"m", ".m", "_m", ".", "#", "c", ".c"};
         for(int j = 0; j < ArraySize(suffixes); j++)
         {
            string altSymbol = m_pairs[i] + suffixes[j];
            if(SymbolSelect(altSymbol, true))
            {
               m_pairs[i] = altSymbol;
               m_pairsValid[i] = true;
               break;
            }
         }
      }
   }
}

//+------------------------------------------------------------------+
//| 更新                                                              |
//+------------------------------------------------------------------+
void CCurrencyStrength::Update()
{
   //--- 前回の値を保存
   for(int i = 0; i < 8; i++)
   {
      m_currencies[i].prevStrength = m_currencies[i].strength;
   }
   
   //--- 強度を計算
   CalculateStrengths();
   
   //--- 正規化
   NormalizeStrengths();
   
   //--- モメンタムを計算
   for(int i = 0; i < 8; i++)
   {
      m_currencies[i].momentum = m_currencies[i].strength - m_currencies[i].prevStrength;
   }
}

//+------------------------------------------------------------------+
//| ペアの変化率を取得                                                |
//+------------------------------------------------------------------+
double CCurrencyStrength::GetPairChange(string symbol)
{
   double closes[];
   ArraySetAsSeries(closes, true);
   
   if(CopyClose(symbol, PERIOD_M5, 0, m_period + 1, closes) < m_period + 1)
      return 0;
   
   if(closes[m_period] <= 0) return 0;
   
   //--- 変化率（%）
   double change = (closes[0] - closes[m_period]) / closes[m_period] * 100.0;
   
   return change;
}

//+------------------------------------------------------------------+
//| 強度計算                                                          |
//+------------------------------------------------------------------+
void CCurrencyStrength::CalculateStrengths()
{
   //--- 各通貨の強度をリセット
   for(int i = 0; i < 8; i++)
   {
      m_currencies[i].strength = 0;
   }
   
   //--- 各ペアの変化を通貨強度に反映
   for(int i = 0; i < 28; i++)
   {
      if(!m_pairsValid[i]) continue;
      
      double change = GetPairChange(m_pairs[i]);
      if(change == 0) continue;
      
      //--- ペア名から基軸/決済通貨を取得
      string baseCcy = StringSubstr(m_pairs[i], 0, 3);
      string quoteCcy = StringSubstr(m_pairs[i], 3, 3);
      
      int baseIdx = FindCurrencyIndex(baseCcy);
      int quoteIdx = FindCurrencyIndex(quoteCcy);
      
      if(baseIdx >= 0 && quoteIdx >= 0)
      {
         //--- 上昇 = 基軸通貨が強い、決済通貨が弱い
         m_currencies[baseIdx].strength += change;
         m_currencies[quoteIdx].strength -= change;
      }
   }
   
   //--- 平均化（各通貨は7つのペアに関与）
   for(int i = 0; i < 8; i++)
   {
      m_currencies[i].strength /= 7.0;
   }
}

//+------------------------------------------------------------------+
//| 正規化（-100～+100の範囲に）                                      |
//+------------------------------------------------------------------+
void CCurrencyStrength::NormalizeStrengths()
{
   double maxAbs = 0;
   for(int i = 0; i < 8; i++)
   {
      if(MathAbs(m_currencies[i].strength) > maxAbs)
         maxAbs = MathAbs(m_currencies[i].strength);
   }
   
   if(maxAbs > 0)
   {
      //--- スケーリング係数（適度な範囲に収める）
      double scale = 10.0 / maxAbs;
      if(scale > 100) scale = 100;
      
      for(int i = 0; i < 8; i++)
      {
         m_currencies[i].strength *= scale;
      }
   }
}

//+------------------------------------------------------------------+
//| 通貨インデックスの検索                                            |
//+------------------------------------------------------------------+
int CCurrencyStrength::FindCurrencyIndex(string currency)
{
   for(int i = 0; i < 8; i++)
   {
      if(m_currencies[i].name == currency)
         return i;
   }
   return -1;
}

//+------------------------------------------------------------------+
//| 通貨の強度を取得                                                  |
//+------------------------------------------------------------------+
double CCurrencyStrength::GetStrength(string currency)
{
   int idx = FindCurrencyIndex(currency);
   if(idx >= 0)
      return m_currencies[idx].strength;
   return 0;
}

//+------------------------------------------------------------------+
//| 通貨のモメンタムを取得                                            |
//+------------------------------------------------------------------+
double CCurrencyStrength::GetMomentum(string currency)
{
   int idx = FindCurrencyIndex(currency);
   if(idx >= 0)
      return m_currencies[idx].momentum;
   return 0;
}

//+------------------------------------------------------------------+
//| ソートされた通貨リストを取得                                      |
//+------------------------------------------------------------------+
void CCurrencyStrength::GetSortedCurrencies(string &currencies[], double &strengths[])
{
   ArrayResize(currencies, 8);
   ArrayResize(strengths, 8);
   
   //--- コピー
   for(int i = 0; i < 8; i++)
   {
      currencies[i] = m_currencies[i].name;
      strengths[i] = m_currencies[i].strength;
   }
   
   //--- バブルソート（降順）
   for(int i = 0; i < 7; i++)
   {
      for(int j = i + 1; j < 8; j++)
      {
         if(strengths[j] > strengths[i])
         {
            //--- スワップ
            double tempStrength = strengths[i];
            string tempCurrency = currencies[i];
            strengths[i] = strengths[j];
            currencies[i] = currencies[j];
            strengths[j] = tempStrength;
            currencies[j] = tempCurrency;
         }
      }
   }
}

//+------------------------------------------------------------------+
//| 強い通貨 vs 弱い通貨のチェック                                    |
//+------------------------------------------------------------------+
bool CCurrencyStrength::IsStrongVsWeak(string baseCurrency, string quoteCurrency, double minDiff)
{
   double baseStr = GetStrength(baseCurrency);
   double quoteStr = GetStrength(quoteCurrency);
   
   return (MathAbs(baseStr - quoteStr) >= minDiff);
}
//+------------------------------------------------------------------+

