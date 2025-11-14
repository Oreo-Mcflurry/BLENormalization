//
//  ContentView.swift
//  BLENormalization
//
//  Created by yooinho on 11/14/25.
//

import SwiftUI

struct ContentView: View {
    @StateObject private var bleManager = BLECacheNormalizeManager()

    var body: some View {
        NavigationView {
            VStack(spacing: 30) {
                // 헤더 이미지
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.system(size: 80))
                    .foregroundColor(.blue)
                    .padding(.top, 40)

                // 상태 텍스트
                Text(bleManager.statusText)
                    .font(.headline)
                    .foregroundColor(.secondary)
                    .padding(.horizontal)
                    .multilineTextAlignment(.center)

                // 통계 정보 카드
                VStack(spacing: 20) {
                    StatRowView(title: "발견", value: bleManager.foundCount, color: .blue)
                    StatRowView(title: "큐 대기", value: bleManager.queuedCount, color: .orange)
                    StatRowView(title: "연결 중", value: bleManager.activeCount, color: .purple)
                    StatRowView(title: "정상화 완료", value: bleManager.normalizedCount, color: .green)
                }
                .padding()
                .background(
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Color(.systemBackground))
                        .shadow(color: .black.opacity(0.1), radius: 10, x: 0, y: 5)
                )
                .padding(.horizontal)

                Spacer()

                // 진행 상태 표시
                if bleManager.isRunning {
                    HStack(spacing: 8) {
                        ProgressView()
                            .scaleEffect(0.8)
                        Text("작업 진행 중...")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .padding(.bottom, 10)
                }

                if bleManager.isCompleted {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                        Text("작업이 완료되었습니다")
                            .font(.subheadline)
                            .foregroundColor(.green)
                    }
                    .padding(.bottom, 10)
                }

                // 시작/중지 버튼
                Button(action: {
                    if bleManager.isRunning {
                        bleManager.stopCacheNormalization()
                    } else {
                        bleManager.startCacheNormalization()
                    }
                }) {
                    HStack {
                        Image(systemName: bleManager.isRunning ? "stop.fill" : "play.fill")
                        Text(bleManager.isRunning ? "캐싱 정상화 중지" : "캐싱 정상화 시작")
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(bleManager.isRunning ? Color.red : Color.blue)
                    .foregroundColor(.white)
                    .cornerRadius(12)
                }
                .padding(.horizontal)
                .padding(.bottom, 40)
                .disabled(bleManager.statusText.contains("권한") ||
                         bleManager.statusText.contains("꺼져") ||
                         bleManager.statusText.contains("지원하지"))
            }
            .navigationTitle("BLE 캐싱 정상화")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

/// 통계 정보 행 뷰
struct StatRowView: View {
    let title: String
    let value: Int
    let color: Color

    var body: some View {
        HStack {
            HStack(spacing: 8) {
                Circle()
                    .fill(color)
                    .frame(width: 12, height: 12)
                Text(title)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }

            Spacer()

            Text("\(value)")
                .font(.title2)
                .fontWeight(.bold)
                .foregroundColor(color)
        }
    }
}

#Preview {
    ContentView()
}
