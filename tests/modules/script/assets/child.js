export default {
    setup(entity) {
        if (entity.name === "native") {
            entity.payload.setups++;
            return;
        }
        entity.name = "child";
    },
    destroy(entity) {
        if (entity.name === "native") {
            if (++entity.payload.destroys === 2) spawn().name = "detached";
            return;
        }
        spawn().name = "finished";
    },
};
