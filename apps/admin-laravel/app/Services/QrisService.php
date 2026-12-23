<?php

namespace App\Services;

use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use RuntimeException;

/**
 * Generator QRIS Dinamis Standar Bank Indonesia (ASPI / EMVCo).
 * Mengubah string QRIS Statis menjadi QRIS Dinamis dengan menginjeksi
 * nominal (Tag 54) dan menghitung ulang checksum CRC16 (Tag 63).
 */
class QrisService
{
    protected string $baseString;
    protected string $merchantName;
    protected string $nmid;
    protected string $acquirer;

    public function __construct(?string $baseStringOverride = null)
    {
        $configured = $baseStringOverride !== null
            ? trim($baseStringOverride)
            : trim((string) config('qris.base_string', ''));

        if ($configured === '' && Schema::hasTable('system_settings')) {
            $dbVal = DB::table('system_settings')
                ->whereIn('key', ['qris_base_string', 'payg_static_qris'])
                ->value('value');
            $configured = trim((string) ($dbVal ?? ''));
        }

        $this->baseString = $configured;
        $this->merchantName = (string) config('qris.merchant_name', 'RideOn');
        $this->nmid = (string) config('qris.nmid', '');
        $this->acquirer = (string) config('qris.acquirer', 'DANA Bisnis');

        if ($this->baseString === '') {
            throw new RuntimeException('QRIS_BASE_STRING belum dikonfigurasi di .env atau Pengaturan Keuangan Admin.');
        }
    }

    public function parse(string $payload): array
    {
        $tags = [];
        $i = 0;
        $len = strlen($payload);

        while ($i < $len) {
            if ($i + 4 > $len) {
                break;
            }
            $tag = substr($payload, $i, 2);
            $length = (int) substr($payload, $i + 2, 2);
            $value = substr($payload, $i + 4, $length);
            $tags[$tag] = $value;
            $i += 4 + $length;
        }

        return $tags;
    }

    /**
     * Hitung checksum CRC-16/CCITT-FALSE standar EMVCo.
     */
    public function crc16(string $data): string
    {
        $crc = 0xFFFF;
        for ($i = 0; $i < strlen($data); $i++) {
            $x = (($crc >> 8) ^ ord($data[$i])) & 0xFF;
            $x ^= $x >> 4;
            $crc = (($crc << 8) ^ ($x << 12) ^ ($x << 5) ^ $x) & 0xFFFF;
        }
        return strtoupper(str_pad(dechex($crc), 4, '0', STR_PAD_LEFT));
    }

    public function validateCrc(string $payload): bool
    {
        if (strlen($payload) < 8) {
            return false;
        }
        $dataPart = substr($payload, 0, -4);
        $expectedCrc = substr($payload, -4);
        return strtoupper($this->crc16($dataPart)) === strtoupper($expectedCrc);
    }

    /**
     * Generate QRIS Dinamis dengan nominal tertentu (Rupiah).
     */
    public function generateDynamicQris(int|float $amount, ?string $referenceId = null): string
    {
        $tags = $this->parse($this->baseString);

        // 1. Point of Initiation Method -> Dinamis (12)
        $tags['01'] = '12';

        // 2. Tag 54 (Transaction Amount)
        $tags['54'] = (string) (int) round($amount);

        // 3. Hapus Tag 63 lama (akan dihitung ulang)
        unset($tags['63']);

        $orderedKeys = array_keys($tags);
        usort($orderedKeys, fn ($a, $b) => (int) $a <=> (int) $b);

        $reconstructed = '';
        foreach ($orderedKeys as $key) {
            $val = $tags[$key];
            $reconstructed .= $key . sprintf('%02d', strlen($val)) . $val;
        }

        $reconstructed .= '6304';
        return $reconstructed . $this->crc16($reconstructed);
    }

    public function getQrImageUrl(string $payload, int $size = 350): string
    {
        return 'https://api.qrserver.com/v1/create-qr-code/?size=' . $size . 'x' . $size . '&margin=15&data=' . urlencode($payload);
    }

    public function getMerchantName(?string $payload = null): string
    {
        if ($payload) {
            $tags = $this->parse($payload);
            if (!empty($tags['59'])) {
                return $tags['59'];
            }
        }
        return $this->merchantName;
    }

    public function getMerchantNmid(?string $payload = null): string
    {
        if ($payload) {
            $tags = $this->parse($payload);
            if (!empty($tags['51'])) {
                if (preg_match('/0215(ID\d{13})/', $tags['51'], $matches)) {
                    return $matches[1];
                }
                if (preg_match('/(ID\d+)/', $tags['51'], $matches)) {
                    return substr($matches[1], 0, 15);
                }
            }
        }
        return $this->nmid;
    }

    public function getAcquirer(): string
    {
        return $this->acquirer;
    }

    public function getBaseString(): string
    {
        return $this->baseString;
    }
}
