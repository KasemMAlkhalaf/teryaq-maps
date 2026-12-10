<?php

namespace Tests\Feature;

use Tests\TestCase;

/** Guards against tests wiping the development database. */
class TestDatabaseTest extends TestCase
{
    public function test_tests_use_in_memory_sqlite(): void
    {
        $this->assertSame('sqlite', config('database.default'));
        $this->assertSame(':memory:', config('database.connections.sqlite.database'));
    }
}
