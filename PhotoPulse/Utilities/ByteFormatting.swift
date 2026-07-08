//  ByteFormatting.swift
//  Human-readable byte counts, .file style (e.g. "1.2 GB").

import Foundation

func formattedBytes(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}
