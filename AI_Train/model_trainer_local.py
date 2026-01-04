"""
LSTMモデルの訓練スクリプト（ローカルGPU版）
GPU/RAMメモリ制限オプション付き
"""

import os
import gc
import numpy as np
import torch
import torch.nn as nn
from torch.utils.data import DataLoader, TensorDataset
from sklearn.model_selection import train_test_split
from sklearn.preprocessing import StandardScaler
from sklearn.metrics import roc_auc_score
import pickle
import argparse
from typing import Tuple


class PriceDirectionLSTM(nn.Module):
    """価格方向予測用LSTMモデル"""
    def __init__(self, input_size: int, hidden_size: int = 64, 
                 num_layers: int = 2, dropout: float = 0.3):
        super(PriceDirectionLSTM, self).__init__()
        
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
            # Sigmoid removed - using BCEWithLogitsLoss for AMP compatibility
        )
    
    def forward(self, x):
        lstm_out, _ = self.lstm(x)
        return self.fc(lstm_out[:, -1, :])


def setup_gpu(memory_fraction: float = 0.5, gpu_id: int = 0):
    """
    GPU設定（メモリ制限付き）
    
    Args:
        memory_fraction: GPUメモリの使用割合 (0.0-1.0)
        gpu_id: 使用するGPUのID
    """
    if not torch.cuda.is_available():
        print("CUDA is not available. Using CPU.")
        return torch.device('cpu')
    
    # GPU選択
    torch.cuda.set_device(gpu_id)
    device = torch.device(f'cuda:{gpu_id}')
    
    # メモリ使用量を制限
    torch.cuda.set_per_process_memory_fraction(memory_fraction, gpu_id)
    
    # メモリキャッシュをクリア
    torch.cuda.empty_cache()
    gc.collect()
    
    # GPU情報表示
    gpu_name = torch.cuda.get_device_name(gpu_id)
    total_memory = torch.cuda.get_device_properties(gpu_id).total_memory / 1024**3
    allowed_memory = total_memory * memory_fraction
    
    print(f"GPU: {gpu_name}")
    print(f"Total Memory: {total_memory:.2f} GB")
    print(f"Memory Limit: {allowed_memory:.2f} GB ({memory_fraction*100:.0f}%)")
    
    return device


def load_data_chunked(data_dir: str, max_samples: int = None) -> Tuple[np.ndarray, np.ndarray]:
    """
    データを読み込み（サンプル数制限オプション付き）
    """
    X = np.load(os.path.join(data_dir, "X_train.npy"))
    y = np.load(os.path.join(data_dir, "y_train.npy"))
    
    if max_samples and len(X) > max_samples:
        # ランダムにサンプリング
        indices = np.random.choice(len(X), max_samples, replace=False)
        X = X[indices]
        y = y[indices]
        print(f"Sampled {max_samples} from {len(X)} total samples")
    
    print(f"Loaded data: X={X.shape}, y={y.shape}")
    return X, y


def train_with_gradient_accumulation(
    model: nn.Module,
    train_loader: DataLoader,
    val_loader: DataLoader,
    device: torch.device,
    epochs: int = 100,
    learning_rate: float = 0.001,
    patience: int = 15,
    accumulation_steps: int = 4,
    use_amp: bool = True,
    save_dir: str = "models"
) -> dict:
    """
    勾配累積とAMP（混合精度）を使用した訓練
    メモリ効率が良い
    """
    model = model.to(device)
    
    criterion = nn.BCEWithLogitsLoss()  # AMP compatible
    optimizer = torch.optim.Adam(model.parameters(), lr=learning_rate)
    scheduler = torch.optim.lr_scheduler.ReduceLROnPlateau(
        optimizer, mode='max', factor=0.5, patience=5
    )
    
    # 混合精度訓練用
    scaler = torch.amp.GradScaler('cuda') if use_amp and device.type == 'cuda' else None
    
    best_val_auc = 0
    patience_counter = 0
    history = {'train_loss': [], 'val_auc': []}
    
    print(f"\nTraining with:")
    print(f"  - Gradient Accumulation: {accumulation_steps} steps")
    print(f"  - Mixed Precision (AMP): {use_amp and device.type == 'cuda'}")
    print(f"  - Device: {device}")
    print()
    
    for epoch in range(epochs):
        # 訓練フェーズ
        model.train()
        train_loss = 0
        optimizer.zero_grad()
        
        for batch_idx, (X_batch, y_batch) in enumerate(train_loader):
            X_batch = X_batch.to(device)
            y_batch = y_batch.to(device)
            
            # 混合精度
            if scaler:
                with torch.amp.autocast('cuda'):
                    outputs = model(X_batch)
                    loss = criterion(outputs.squeeze(), y_batch)
                    loss = loss / accumulation_steps
                
                scaler.scale(loss).backward()
                
                if (batch_idx + 1) % accumulation_steps == 0:
                    scaler.step(optimizer)
                    scaler.update()
                    optimizer.zero_grad()
            else:
                outputs = model(X_batch)
                loss = criterion(outputs.squeeze(), y_batch)
                loss = loss / accumulation_steps
                loss.backward()
                
                if (batch_idx + 1) % accumulation_steps == 0:
                    optimizer.step()
                    optimizer.zero_grad()
            
            train_loss += loss.item() * accumulation_steps
            
            # メモリ解放
            del X_batch, y_batch, outputs, loss
        
        train_loss /= len(train_loader)
        
        # 検証フェーズ
        model.eval()
        all_preds = []
        all_labels = []
        
        with torch.no_grad():
            for X_batch, y_batch in val_loader:
                X_batch = X_batch.to(device)
                
                if scaler:
                    with torch.amp.autocast('cuda'):
                        outputs = model(X_batch)
                else:
                    outputs = model(X_batch)
                
                # Apply sigmoid for probability (model outputs logits)
                probs = torch.sigmoid(outputs.squeeze()).cpu().numpy()
                all_preds.extend(probs)
                all_labels.extend(y_batch.numpy())
                
                del X_batch, outputs
        
        val_auc = roc_auc_score(all_labels, all_preds)
        
        history['train_loss'].append(train_loss)
        history['val_auc'].append(val_auc)
        
        scheduler.step(val_auc)
        
        # メモリ使用量表示
        if device.type == 'cuda':
            mem_used = torch.cuda.memory_allocated() / 1024**3
            mem_cached = torch.cuda.memory_reserved() / 1024**3
            mem_info = f" | GPU Mem: {mem_used:.2f}/{mem_cached:.2f} GB"
        else:
            mem_info = ""
        
        print(f"Epoch {epoch+1}/{epochs} - "
              f"Loss: {train_loss:.4f} - "
              f"Val AUC: {val_auc:.4f}{mem_info}")
        
        # Early Stopping
        if val_auc > best_val_auc:
            best_val_auc = val_auc
            patience_counter = 0
            torch.save(model.state_dict(), os.path.join(save_dir, 'best_model.pt'))
            print(f"  -> Best model saved (AUC: {val_auc:.4f})")
        else:
            patience_counter += 1
            if patience_counter >= patience:
                print(f"Early stopping at epoch {epoch+1}")
                break
        
        # 定期的にメモリ解放
        if (epoch + 1) % 10 == 0:
            torch.cuda.empty_cache()
            gc.collect()
    
    model.load_state_dict(torch.load(os.path.join(save_dir, 'best_model.pt'), weights_only=True))
    return history


def main():
    parser = argparse.ArgumentParser(description='Train LSTM model with GPU memory limits')
    
    # GPU設定
    parser.add_argument('--gpu-memory', type=float, default=0.5,
                        help='GPU memory fraction to use (0.0-1.0, default: 0.5)')
    parser.add_argument('--gpu-id', type=int, default=0,
                        help='GPU device ID (default: 0)')
    parser.add_argument('--cpu', action='store_true',
                        help='Force CPU mode')
    
    # データ設定
    parser.add_argument('--max-samples', type=int, default=None,
                        help='Max samples to use (for memory saving)')
    parser.add_argument('--batch-size', type=int, default=32,
                        help='Batch size (default: 32, smaller = less memory)')
    
    # 訓練設定
    parser.add_argument('--epochs', type=int, default=100)
    parser.add_argument('--accumulation-steps', type=int, default=4,
                        help='Gradient accumulation steps (default: 4)')
    parser.add_argument('--no-amp', action='store_true',
                        help='Disable mixed precision training')
    
    # モデル設定
    parser.add_argument('--hidden-size', type=int, default=64)
    parser.add_argument('--num-layers', type=int, default=2)
    parser.add_argument('--dropout', type=float, default=0.3)
    
    args = parser.parse_args()
    
    # ディレクトリ
    data_dir = "data"
    save_dir = "models"
    os.makedirs(save_dir, exist_ok=True)
    
    # GPU設定
    if args.cpu:
        device = torch.device('cpu')
        print("Using CPU mode")
    else:
        device = setup_gpu(args.gpu_memory, args.gpu_id)
    
    # データ読み込み
    print("\nLoading data...")
    X, y = load_data_chunked(data_dir, args.max_samples)
    
    if len(X) == 0:
        print("No data found. Run data_collector.py first.")
        return
    
    n_features = X.shape[2]
    sequence_length = X.shape[1]
    
    # データ分割
    print("\nSplitting data...")
    X_temp, X_test, y_temp, y_test = train_test_split(
        X, y, test_size=0.15, random_state=42
    )
    X_train, X_val, y_train, y_val = train_test_split(
        X_temp, y_temp, test_size=0.18, random_state=42
    )
    
    # メモリ解放
    del X, y, X_temp, y_temp
    gc.collect()
    
    print(f"Train: {len(X_train)}, Val: {len(X_val)}, Test: {len(X_test)}")
    
    # 正規化
    print("\nNormalizing data...")
    scaler = StandardScaler()
    X_train = scaler.fit_transform(X_train.reshape(-1, n_features)).reshape(-1, sequence_length, n_features)
    X_val = scaler.transform(X_val.reshape(-1, n_features)).reshape(-1, sequence_length, n_features)
    X_test = scaler.transform(X_test.reshape(-1, n_features)).reshape(-1, sequence_length, n_features)
    
    # スケーラー保存
    with open(os.path.join(save_dir, "scaler.pkl"), 'wb') as f:
        pickle.dump(scaler, f)
    np.save(os.path.join(save_dir, "scaler_mean.npy"), scaler.mean_)
    np.save(os.path.join(save_dir, "scaler_scale.npy"), scaler.scale_)
    
    # DataLoader (pin_memory=TrueでGPU転送を高速化)
    train_loader = DataLoader(
        TensorDataset(torch.FloatTensor(X_train), torch.FloatTensor(y_train)),
        batch_size=args.batch_size, shuffle=True,
        pin_memory=(device.type == 'cuda'), num_workers=0
    )
    val_loader = DataLoader(
        TensorDataset(torch.FloatTensor(X_val), torch.FloatTensor(y_val)),
        batch_size=args.batch_size,
        pin_memory=(device.type == 'cuda'), num_workers=0
    )
    test_loader = DataLoader(
        TensorDataset(torch.FloatTensor(X_test), torch.FloatTensor(y_test)),
        batch_size=args.batch_size,
        pin_memory=(device.type == 'cuda'), num_workers=0
    )
    
    # モデル構築
    print("\nBuilding model...")
    model = PriceDirectionLSTM(
        input_size=n_features,
        hidden_size=args.hidden_size,
        num_layers=args.num_layers,
        dropout=args.dropout
    )
    
    # パラメータ数表示
    total_params = sum(p.numel() for p in model.parameters())
    print(f"Total parameters: {total_params:,}")
    
    # 訓練
    print("\nTraining model...")
    history = train_with_gradient_accumulation(
        model,
        train_loader,
        val_loader,
        device,
        epochs=args.epochs,
        accumulation_steps=args.accumulation_steps,
        use_amp=not args.no_amp,
        save_dir=save_dir
    )
    
    # 評価
    print("\nEvaluating on test set...")
    model.eval()
    all_preds, all_labels = [], []
    
    with torch.no_grad():
        for X_batch, y_batch in test_loader:
            X_batch = X_batch.to(device)
            outputs = model(X_batch)
            # Apply sigmoid for probability (model outputs logits)
            probs = torch.sigmoid(outputs.squeeze()).cpu().numpy()
            all_preds.extend(probs)
            all_labels.extend(y_batch.numpy())
    
    all_preds = np.array(all_preds)
    all_labels = np.array(all_labels)
    y_pred = (all_preds > 0.5).astype(int)
    
    accuracy = np.mean(y_pred == all_labels)
    tp = np.sum((y_pred == 1) & (all_labels == 1))
    tn = np.sum((y_pred == 0) & (all_labels == 0))
    fp = np.sum((y_pred == 1) & (all_labels == 0))
    fn = np.sum((y_pred == 0) & (all_labels == 1))
    
    print("\n" + "=" * 50)
    print("Test Results")
    print("=" * 50)
    print(f"Accuracy:  {accuracy:.4f}")
    print(f"Precision: {tp/(tp+fp) if (tp+fp) > 0 else 0:.4f}")
    print(f"Recall:    {tp/(tp+fn) if (tp+fn) > 0 else 0:.4f}")
    print(f"TP: {tp}, FP: {fp}, FN: {fn}, TN: {tn}")
    
    # 設定保存
    config = {
        'sequence_length': sequence_length,
        'n_features': n_features,
        'hidden_size': args.hidden_size,
        'num_layers': args.num_layers,
        'dropout_rate': args.dropout,
        'prediction_bars': 6,
        'results': {'accuracy': float(accuracy)}
    }
    
    with open(os.path.join(save_dir, 'model_config.pkl'), 'wb') as f:
        pickle.dump(config, f)
    
    print(f"\nModel saved to {save_dir}/")
    print("Run export_onnx.py to convert to ONNX format")


if __name__ == "__main__":
    main()

