"""
LSTMモデルの訓練スクリプト（PyTorch版）
30分先の価格方向を予測
"""

import os
import numpy as np
import torch
import torch.nn as nn
from torch.utils.data import DataLoader, TensorDataset
from sklearn.model_selection import train_test_split
from sklearn.preprocessing import StandardScaler
import pickle
from typing import Tuple


class PriceDirectionLSTM(nn.Module):
    """
    価格方向予測用LSTMモデル
    """
    def __init__(self, input_size: int, hidden_size: int = 64, 
                 num_layers: int = 2, dropout: float = 0.3):
        super(PriceDirectionLSTM, self).__init__()
        
        self.hidden_size = hidden_size
        self.num_layers = num_layers
        
        self.lstm = nn.LSTM(
            input_size=input_size,
            hidden_size=hidden_size,
            num_layers=num_layers,
            batch_first=True,
            dropout=dropout if num_layers > 1 else 0
        )
        
        self.fc = nn.Sequential(
            nn.Linear(hidden_size, 32),
            nn.ReLU(),
            nn.Dropout(dropout),
            nn.Linear(32, 1)
            # Sigmoid removed - using BCEWithLogitsLoss
        )
    
    def forward(self, x):
        # LSTM層
        lstm_out, _ = self.lstm(x)
        
        # 最後の時間ステップの出力のみ使用
        last_output = lstm_out[:, -1, :]
        
        # 全結合層
        out = self.fc(last_output)
        return out


def load_data(data_dir: str = "data") -> Tuple[np.ndarray, np.ndarray]:
    """保存されたデータを読み込み"""
    X = np.load(os.path.join(data_dir, "X_train.npy"))
    y = np.load(os.path.join(data_dir, "y_train.npy"))
    
    print(f"Loaded data: X={X.shape}, y={y.shape}")
    return X, y


def normalize_data(X_train: np.ndarray, X_val: np.ndarray, 
                   X_test: np.ndarray, save_dir: str = "models") -> Tuple[np.ndarray, np.ndarray, np.ndarray]:
    """
    データを正規化
    """
    n_samples, seq_len, n_features = X_train.shape
    
    # 2Dに変換して標準化
    X_train_2d = X_train.reshape(-1, n_features)
    X_val_2d = X_val.reshape(-1, n_features)
    X_test_2d = X_test.reshape(-1, n_features)
    
    scaler = StandardScaler()
    X_train_scaled = scaler.fit_transform(X_train_2d)
    X_val_scaled = scaler.transform(X_val_2d)
    X_test_scaled = scaler.transform(X_test_2d)
    
    # 3Dに戻す
    X_train_scaled = X_train_scaled.reshape(-1, seq_len, n_features)
    X_val_scaled = X_val_scaled.reshape(-1, seq_len, n_features)
    X_test_scaled = X_test_scaled.reshape(-1, seq_len, n_features)
    
    # スケーラーを保存
    os.makedirs(save_dir, exist_ok=True)
    with open(os.path.join(save_dir, "scaler.pkl"), 'wb') as f:
        pickle.dump(scaler, f)
    
    # ONNXで使用するためにスケーラーパラメータも保存
    np.save(os.path.join(save_dir, "scaler_mean.npy"), scaler.mean_)
    np.save(os.path.join(save_dir, "scaler_scale.npy"), scaler.scale_)
    
    print(f"Scaler saved to {save_dir}/")
    
    return X_train_scaled, X_val_scaled, X_test_scaled


def train_model(model: nn.Module, 
                train_loader: DataLoader,
                val_loader: DataLoader,
                epochs: int = 100,
                learning_rate: float = 0.001,
                patience: int = 15,
                save_dir: str = "models",
                device: torch.device = None) -> dict:
    """
    モデルを訓練
    """
    if device is None:
        device = torch.device('cuda' if torch.cuda.is_available() else 'cpu')
    
    model = model.to(device)
    
    criterion = nn.BCEWithLogitsLoss()
    optimizer = torch.optim.Adam(model.parameters(), lr=learning_rate)
    scheduler = torch.optim.lr_scheduler.ReduceLROnPlateau(
        optimizer, mode='max', factor=0.5, patience=5, verbose=True
    )
    
    best_val_auc = 0
    patience_counter = 0
    history = {'train_loss': [], 'val_loss': [], 'val_acc': [], 'val_auc': []}
    
    for epoch in range(epochs):
        # 訓練フェーズ
        model.train()
        train_loss = 0
        
        for X_batch, y_batch in train_loader:
            X_batch = X_batch.to(device)
            y_batch = y_batch.to(device)
            
            optimizer.zero_grad()
            outputs = model(X_batch)
            loss = criterion(outputs.squeeze(), y_batch)
            loss.backward()
            optimizer.step()
            
            train_loss += loss.item()
        
        train_loss /= len(train_loader)
        
        # 検証フェーズ
        model.eval()
        val_loss = 0
        all_preds = []
        all_labels = []
        
        with torch.no_grad():
            for X_batch, y_batch in val_loader:
                X_batch = X_batch.to(device)
                y_batch = y_batch.to(device)
                
                outputs = model(X_batch)
                loss = criterion(outputs.squeeze(), y_batch)
                val_loss += loss.item()
                
                # Apply sigmoid for probability
                probs = torch.sigmoid(outputs.squeeze()).cpu().numpy()
                all_preds.extend(probs)
                all_labels.extend(y_batch.cpu().numpy())
        
        val_loss /= len(val_loader)
        
        # メトリクス計算
        all_preds = np.array(all_preds)
        all_labels = np.array(all_labels)
        val_acc = np.mean((all_preds > 0.5).astype(int) == all_labels)
        
        # 簡易AUC計算
        from sklearn.metrics import roc_auc_score
        try:
            val_auc = roc_auc_score(all_labels, all_preds)
        except:
            val_auc = 0.5
        
        history['train_loss'].append(train_loss)
        history['val_loss'].append(val_loss)
        history['val_acc'].append(val_acc)
        history['val_auc'].append(val_auc)
        
        # スケジューラー更新
        scheduler.step(val_auc)
        
        print(f"Epoch {epoch+1}/{epochs} - "
              f"Train Loss: {train_loss:.4f} - "
              f"Val Loss: {val_loss:.4f} - "
              f"Val Acc: {val_acc:.4f} - "
              f"Val AUC: {val_auc:.4f}")
        
        # Early Stopping
        if val_auc > best_val_auc:
            best_val_auc = val_auc
            patience_counter = 0
            
            # ベストモデルを保存
            torch.save(model.state_dict(), os.path.join(save_dir, 'best_model.pt'))
            print(f"  -> New best model saved (AUC: {val_auc:.4f})")
        else:
            patience_counter += 1
            if patience_counter >= patience:
                print(f"Early stopping at epoch {epoch+1}")
                break
    
    # ベストモデルをロード
    model.load_state_dict(torch.load(os.path.join(save_dir, 'best_model.pt'), weights_only=True))
    
    return history


def evaluate_model(model: nn.Module, 
                   test_loader: DataLoader,
                   device: torch.device = None) -> dict:
    """
    モデルを評価
    """
    if device is None:
        device = torch.device('cuda' if torch.cuda.is_available() else 'cpu')
    
    model = model.to(device)
    model.eval()
    
    all_preds = []
    all_labels = []
    
    with torch.no_grad():
        for X_batch, y_batch in test_loader:
            X_batch = X_batch.to(device)
            outputs = model(X_batch)
            # Apply sigmoid for probability
            probs = torch.sigmoid(outputs.squeeze()).cpu().numpy()
            all_preds.extend(probs)
            all_labels.extend(y_batch.numpy())
    
    all_preds = np.array(all_preds)
    all_labels = np.array(all_labels)
    y_pred = (all_preds > 0.5).astype(int)
    
    # メトリクス計算
    accuracy = np.mean(y_pred == all_labels)
    
    tp = np.sum((y_pred == 1) & (all_labels == 1))
    tn = np.sum((y_pred == 0) & (all_labels == 0))
    fp = np.sum((y_pred == 1) & (all_labels == 0))
    fn = np.sum((y_pred == 0) & (all_labels == 1))
    
    precision = tp / (tp + fp) if (tp + fp) > 0 else 0
    recall = tp / (tp + fn) if (tp + fn) > 0 else 0
    f1 = 2 * precision * recall / (precision + recall) if (precision + recall) > 0 else 0
    
    results = {
        'accuracy': accuracy,
        'precision': precision,
        'recall': recall,
        'f1': f1,
        'tp': int(tp),
        'tn': int(tn),
        'fp': int(fp),
        'fn': int(fn)
    }
    
    print("\n" + "=" * 50)
    print("Model Evaluation Results")
    print("=" * 50)
    print(f"Accuracy:  {accuracy:.4f}")
    print(f"Precision: {precision:.4f}")
    print(f"Recall:    {recall:.4f}")
    print(f"F1 Score:  {f1:.4f}")
    print(f"\nConfusion Matrix:")
    print(f"  TP: {tp}, FP: {fp}")
    print(f"  FN: {fn}, TN: {tn}")
    print("=" * 50)
    
    return results


def main():
    """メイン処理"""
    # 設定
    data_dir = "data"
    save_dir = "models"
    sequence_length = 12
    hidden_size = 64
    num_layers = 2
    dropout_rate = 0.3
    epochs = 100
    batch_size = 64
    learning_rate = 0.001
    
    os.makedirs(save_dir, exist_ok=True)
    
    # デバイス設定
    device = torch.device('cuda' if torch.cuda.is_available() else 'cpu')
    print(f"Using device: {device}")
    
    # データ読み込み
    print("Loading data...")
    X, y = load_data(data_dir)
    
    if len(X) == 0:
        print("No data found. Run data_collector.py first.")
        return
    
    n_features = X.shape[2]
    
    # データ分割
    print("\nSplitting data...")
    X_temp, X_test, y_temp, y_test = train_test_split(
        X, y, test_size=0.15, random_state=42, shuffle=True
    )
    X_train, X_val, y_train, y_val = train_test_split(
        X_temp, y_temp, test_size=0.18, random_state=42, shuffle=True
    )
    
    print(f"Train: {len(X_train)}, Val: {len(X_val)}, Test: {len(X_test)}")
    
    # 正規化
    print("\nNormalizing data...")
    X_train, X_val, X_test = normalize_data(X_train, X_val, X_test, save_dir)
    
    # PyTorchテンソルに変換
    X_train_t = torch.FloatTensor(X_train)
    y_train_t = torch.FloatTensor(y_train)
    X_val_t = torch.FloatTensor(X_val)
    y_val_t = torch.FloatTensor(y_val)
    X_test_t = torch.FloatTensor(X_test)
    y_test_t = torch.FloatTensor(y_test)
    
    # DataLoader作成
    train_dataset = TensorDataset(X_train_t, y_train_t)
    val_dataset = TensorDataset(X_val_t, y_val_t)
    test_dataset = TensorDataset(X_test_t, y_test_t)
    
    train_loader = DataLoader(train_dataset, batch_size=batch_size, shuffle=True)
    val_loader = DataLoader(val_dataset, batch_size=batch_size)
    test_loader = DataLoader(test_dataset, batch_size=batch_size)
    
    # モデル構築
    print("\nBuilding model...")
    model = PriceDirectionLSTM(
        input_size=n_features,
        hidden_size=hidden_size,
        num_layers=num_layers,
        dropout=dropout_rate
    )
    print(model)
    
    # 訓練
    print("\nTraining model...")
    history = train_model(
        model, 
        train_loader,
        val_loader,
        epochs=epochs,
        learning_rate=learning_rate,
        save_dir=save_dir,
        device=device
    )
    
    # 評価
    print("\nEvaluating model...")
    results = evaluate_model(model, test_loader, device)
    
    # モデル保存（PyTorch形式）
    torch.save(model.state_dict(), os.path.join(save_dir, 'final_model.pt'))
    print(f"\nModel saved to {save_dir}/final_model.pt")
    
    # 設定を保存
    config = {
        'sequence_length': sequence_length,
        'n_features': n_features,
        'hidden_size': hidden_size,
        'num_layers': num_layers,
        'dropout_rate': dropout_rate,
        'prediction_bars': 6,
        'results': results
    }
    
    with open(os.path.join(save_dir, 'model_config.pkl'), 'wb') as f:
        pickle.dump(config, f)
    
    print("\nTraining completed!")


if __name__ == "__main__":
    main()
