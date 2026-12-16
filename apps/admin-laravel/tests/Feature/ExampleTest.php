<?php

namespace Tests\Feature;

use Tests\TestCase;

class ExampleTest extends TestCase
{
    public function test_health_and_login_endpoints_return_ok(): void
    {
        $this->get('/health')
            ->assertStatus(200)
            ->assertJson(['status' => 'ok', 'service' => 'rideon-admin-laravel9']);

        $this->get('/login')
            ->assertStatus(200)
            ->assertSee('RideOn Web Admin')
            ->assertDontSee('RideOnAdmin2026!');
    }
}
