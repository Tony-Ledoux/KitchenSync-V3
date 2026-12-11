package be.kitchensync.gateway.filter;

import org.springframework.core.Ordered;
import org.springframework.web.server.ServerWebExchange;
import org.springframework.web.server.WebFilter;
import org.springframework.web.server.WebFilterChain;
import reactor.core.publisher.Mono;

/**
 * Geeft een {@link WebFilter} (die {@link Ordered} niet implementeert) een
 * expliciete volgorde — noodzakelijk omdat Spring WebFilters die geen
 * {@code Ordered} zijn standaard het laagste prioriteitsniveau krijgen.
 */
public class OrderedWebFilter implements WebFilter, Ordered {

    private final WebFilter delegate;
    private final int order;

    public OrderedWebFilter(WebFilter delegate, int order) {
        this.delegate = delegate;
        this.order = order;
    }

    @Override
    public Mono<Void> filter(ServerWebExchange exchange, WebFilterChain chain) {
        return delegate.filter(exchange, chain);
    }

    @Override
    public int getOrder() {
        return order;
    }
}
