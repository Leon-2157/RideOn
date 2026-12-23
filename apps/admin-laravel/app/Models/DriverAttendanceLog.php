<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class DriverAttendanceLog extends Model
{
    protected $table = 'driver_attendance_logs';
    protected $keyType = 'string';
    public $incrementing = false;

    protected $guarded = [];

    protected $casts = [
        'attendance_date' => 'date',
        'online_at' => 'datetime',
        'offline_at' => 'datetime',
        'duration_minutes' => 'integer',
    ];

    public function driver()
    {
        return $this->belongsTo(Driver::class, 'driver_id', 'id');
    }

    public function recorder()
    {
        return $this->belongsTo(User::class, 'recorded_by', 'id');
    }
}
